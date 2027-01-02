"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { requireNormalAccount } from "@/lib/auth/access";
import { createServiceRoleClient } from "@/lib/supabase/service-role";
import { loadMpesaConfig } from "@/lib/payments/mpesa-config";
import { mpesaAvailability, mpesaNumberAllowed } from "@/lib/payments/mpesa-availability";
import { loadPriceSurcharge, withSurcharge } from "@/lib/finance/surcharge";
import { canManageBusiness } from "@/lib/businesses/permissions";
import { hasValidAttachmentSignature, PAYMENT_PROOF_TYPES } from "@/lib/publications/attachment-validation";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const PROOF_EXTENSIONS: Record<string, string> = {
  "image/jpeg": "jpg",
  "image/png": "png",
  "image/webp": "webp",
  "application/pdf": "pdf",
};

/** Checked before a request is recorded: an open request blocks the next purchase. */
async function mpesaBlocker(msisdn: string): Promise<"mpesa-unavailable" | "mpesa-test-number" | null> {
  try {
    const config = await loadMpesaConfig(createServiceRoleClient());
    if (!mpesaAvailability(config).credits) return "mpesa-unavailable";
    return mpesaNumberAllowed(config, msisdn) ? null : "mpesa-test-number";
  } catch {
    return "mpesa-unavailable";
  }
}

export async function requestCreditPurchase(formData: FormData) {
  const context = await requireNormalAccount();
  if (!context.user) redirect("/login?next=/dashboard/monetizacao/creditos");
  const { supabase, user } = context;

  const businessId = String(formData.get("business_id") || "").trim();
  const packageId = String(formData.get("package_id") || "").trim();
  const paymentMethod = String(formData.get("payment_method") || "MPESA");
  const mpesaMsisdn = String(formData.get("mpesa_msisdn") || "").trim();
  const notes = String(formData.get("notes") || "").trim();
  if (!UUID.test(businessId) || !UUID.test(packageId) ||
      !["MPESA", "BANK_TRANSFER"].includes(paymentMethod) || notes.length > 2000 ||
      (paymentMethod === "MPESA" && !/^2588[45][0-9]{7}$/.test(mpesaMsisdn))) {
    redirect("/dashboard/monetizacao/creditos?error=purchase");
  }
  if (!(await canManageBusiness(supabase, user.id, businessId))) {
    redirect("/dashboard/monetizacao/creditos?error=forbidden");
  }

  if (paymentMethod === "MPESA") {
    const blocker = await mpesaBlocker(mpesaMsisdn);
    if (blocker) redirect("/dashboard/monetizacao/creditos?error=" + blocker);
  }

  const { data: pendingPurchase, error: pendingError } = await supabase
    .from("credit_purchase_requests")
    .select("id")
    .eq("business_id", businessId)
    .in("status", ["REQUESTED", "PAYMENT_PENDING"])
    .limit(1)
    .maybeSingle();
  if (pendingError) redirect("/dashboard/monetizacao/creditos?error=purchase");
  if (pendingPurchase) redirect("/dashboard/monetizacao/creditos?error=pending");

  const proofEntry = formData.get("proof");
  const proof = proofEntry instanceof File && proofEntry.size > 0 ? proofEntry : null;
  if (paymentMethod === "BANK_TRANSFER" && !proof) {
    redirect("/dashboard/monetizacao/creditos?error=proof");
  }
  if (proof && (
    proof.size > 10 * 1024 * 1024 ||
    !PAYMENT_PROOF_TYPES.has(proof.type) ||
    !(await hasValidAttachmentSignature(proof))
  )) {
    redirect("/dashboard/monetizacao/creditos?error=proof");
  }

  const { data: pkg, error: packageError } = await supabase
    .from("credit_packages")
    .select("id,price_mzn,credit_volume")
    .eq("id", packageId)
    .eq("active", true)
    .maybeSingle();
  if (packageError || !pkg) redirect("/dashboard/monetizacao/creditos?error=purchase");

  const surcharge = await loadPriceSurcharge(supabase).catch(() => null);
  if (surcharge === null) redirect("/dashboard/monetizacao/creditos?error=purchase");

  let proofPath: string | null = null;
  if (proof) {
    const extension = PROOF_EXTENSIONS[proof.type];
    proofPath = user.id + "/" + crypto.randomUUID() + "." + extension;
    const { error: uploadError } = await supabase.storage
      .from("payment-proofs")
      .upload(proofPath, proof, { contentType: proof.type, upsert: false });
    if (uploadError) redirect("/dashboard/monetizacao/creditos?error=proof");
  }

  const paymentReference = "ME" + crypto.randomUUID().replaceAll("-", "").slice(0, 12).toUpperCase();
  const { data: createdRequest, error } = await supabase.from("credit_purchase_requests").insert({
    business_id: businessId,
    package_id: packageId,
    requester_user_id: user.id,
    amount_mzn: withSurcharge(pkg.price_mzn, surcharge),
    credits: pkg.credit_volume,
    payment_method: paymentMethod,
    payment_reference: paymentReference,
    notes: notes || null,
    status: paymentMethod === "MPESA" ? "PAYMENT_PENDING" : "REQUESTED",
    proof_path: proofPath,
  }).select("id").single();

  if (error || !createdRequest) {
    if (proofPath) {
      const { error: cleanupError } = await supabase.storage.from("payment-proofs").remove([proofPath]);
      if (cleanupError) redirect("/dashboard/monetizacao/creditos?error=cleanup");
    }
    // The partial unique index is the authoritative concurrency guard.
    // PostgreSQL 23505 means another open request won the race after our pre-check.
    if (error.code === "23505") {
      redirect("/dashboard/monetizacao/creditos?error=pending");
    }
    redirect("/dashboard/monetizacao/creditos?error=purchase");
  }

  if (paymentMethod === "MPESA") {
    const { data: { session } } = await supabase.auth.getSession();
    const { error: initiationError } = await supabase.functions.invoke("mpesa-credit-purchase", {
      body: { action: "initiate", request_id: createdRequest.id, msisdn: mpesaMsisdn },
      headers: session?.access_token ? { Authorization: `Bearer ${session.access_token}` } : {},
    });
    if (initiationError) {
      revalidatePath("/dashboard/monetizacao/creditos");
      redirect("/dashboard/monetizacao/creditos?error=mpesa-initiation");
    }
  }

  revalidatePath("/dashboard/monetizacao/creditos");
  revalidatePath("/dashboard/financeiro");
  revalidatePath("/dashboard/admin/monetizacao/creditos");
  redirect("/dashboard/monetizacao/creditos?success=purchase");
}

async function invokeMpesaCreditPurchase(
  supabase: Awaited<ReturnType<typeof requireNormalAccount>>["supabase"],
  body: Record<string, string>,
) {
  const { data: { session } } = await supabase.auth.getSession();
  return supabase.functions.invoke("mpesa-credit-purchase", {
    body,
    headers: session?.access_token ? { Authorization: `Bearer ${session.access_token}` } : {},
  });
}

export async function initiateCreditPurchaseMpesa(formData: FormData) {
  const context = await requireNormalAccount();
  if (!context.user) redirect("/login?next=/dashboard/monetizacao/creditos");
  const requestId = String(formData.get("request_id") || "").trim();
  const msisdn = String(formData.get("mpesa_msisdn") || "").trim();
  if (!UUID.test(requestId) || !/^2588[45][0-9]{7}$/.test(msisdn)) {
    redirect("/dashboard/monetizacao/creditos?error=mpesa-initiation");
  }
  const { data: request, error } = await context.supabase
    .from("credit_purchase_requests")
    .select("business_id,payment_method,status,mpesa_attempt_state")
    .eq("id", requestId).maybeSingle();
  if (error || !request || request.payment_method !== "MPESA"
    || request.status !== "PAYMENT_PENDING"
    || !["NOT_STARTED", "UNKNOWN"].includes(request.mpesa_attempt_state ?? "")
    || !(await canManageBusiness(context.supabase, context.user.id, request.business_id))) {
    redirect("/dashboard/monetizacao/creditos?error=mpesa-initiation");
  }
  const blocker = await mpesaBlocker(msisdn);
  if (blocker) redirect("/dashboard/monetizacao/creditos?error=" + blocker);
  const { error: invokeError } = await invokeMpesaCreditPurchase(context.supabase, {
    action: "initiate", request_id: requestId, msisdn,
  });
  revalidatePath("/dashboard/monetizacao/creditos");
  revalidatePath("/dashboard/admin/monetizacao/creditos");
  if (invokeError) redirect("/dashboard/monetizacao/creditos?error=mpesa-initiation");
  redirect("/dashboard/monetizacao/creditos?success=mpesa-pending");
}

export async function reconcileCreditPurchaseMpesa(formData: FormData) {
  const context = await requireNormalAccount();
  if (!context.user) redirect("/login?next=/dashboard/monetizacao/creditos");
  const requestId = String(formData.get("request_id") || "").trim();
  if (!UUID.test(requestId)) redirect("/dashboard/monetizacao/creditos?error=mpesa-status");
  const { data: request, error } = await context.supabase
    .from("credit_purchase_requests")
    .select("business_id,payment_method,status")
    .eq("id", requestId).maybeSingle();
  if (error || !request || request.payment_method !== "MPESA"
    || !(await canManageBusiness(context.supabase, context.user.id, request.business_id))) {
    redirect("/dashboard/monetizacao/creditos?error=mpesa-status");
  }
  const { data, error: invokeError } = await invokeMpesaCreditPurchase(context.supabase, {
    action: "status", request_id: requestId,
  });
  revalidatePath("/dashboard/monetizacao/creditos");
  revalidatePath("/dashboard/admin/monetizacao/creditos");
  if (invokeError) redirect("/dashboard/monetizacao/creditos?error=mpesa-status");
  redirect(data?.result === "settled" || data?.result === "already_settled"
    ? "/dashboard/monetizacao/creditos?success=mpesa-settled"
    : "/dashboard/monetizacao/creditos?success=mpesa-pending");
}
