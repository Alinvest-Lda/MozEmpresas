"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { requireNormalAccount } from "@/lib/auth/access";
import { isTrustKind, isUuid, trustErrorCode, trustErrorMessage } from "@/lib/businesses/trust";
import { createClient } from "@/lib/supabase/server";

const page = "/dashboard/confianca";
const text = (formData: FormData, name: string) => { const value = formData.get(name); return typeof value === "string" ? value.trim() : ""; };

function refresh(requestId?: string) {
  revalidatePath(page);
  revalidatePath("/dashboard/admin/confianca");
  if (requestId) { revalidatePath(`${page}/${requestId}`); revalidatePath(`/dashboard/admin/confianca/${requestId}`); }
}

export async function createTrustRequest(formData: FormData): Promise<void> {
  const businessId = text(formData, "businessId");
  const kind = text(formData, "kind");
  if (!isUuid(businessId) || !isTrustKind(kind)) redirect(page + "?erro=ERROR");
  const { supabase } = await requireNormalAccount();
  const tender = kind === "DOSSIER" ? {
    title: text(formData, "title"), entity: text(formData, "entity"), reference: text(formData, "reference"),
    deadline: text(formData, "deadline"), scope: text(formData, "scope"),
  } : null;
  const { data, error } = await supabase.rpc("create_business_trust_request", { p_business_id: businessId, p_kind: kind, p_tender: tender });
  if (error || !data) redirect(`${page}?empresa=${businessId}&erro=${trustErrorCode(error?.message ?? "")}`);
  refresh();
  redirect(`${page}/${data}`);
}

export async function cancelTrustRequest(formData: FormData): Promise<void> {
  const id = text(formData, "requestId");
  if (!isUuid(id)) redirect(page);
  const { supabase } = await requireNormalAccount();
  const { error } = await supabase.rpc("cancel_business_trust_request", { p_request_id: id });
  refresh(id);
  redirect(`${page}/${id}?${error ? "erro=" + trustErrorCode(error.message) : "ok=cancelado"}`);
}

export async function submitTrustRequest(formData: FormData): Promise<void> {
  const id = text(formData, "requestId");
  if (!isUuid(id)) redirect(page);
  const { supabase } = await requireNormalAccount();
  const { error } = await supabase.rpc("submit_business_trust_request", { p_request_id: id, p_note: text(formData, "note").slice(0, 1000) || null });
  refresh(id);
  redirect(`${page}/${id}?${error ? "erro=" + trustErrorCode(error.message) : "ok=enviado"}`);
}

export type TrustCertificate = { issuer: string; reference: string; scope: string; issued_on: string; expires_on: string };

/** Runs after the browser uploaded the file, or to reuse one the company already sent. The database checks who may attach what. */
export async function attachTrustDocument(input: { requestId: string; storagePath: string; fileName: string; itemId?: string | null; certificate?: TrustCertificate | null; uploaded: boolean }): Promise<{ error?: string }> {
  if (!isUuid(input.requestId) || (input.itemId && !isUuid(input.itemId)) || typeof input.storagePath !== "string" || typeof input.fileName !== "string") return { error: trustErrorMessage("INVALID_TRUST_DOCUMENT") };
  const supabase = await createClient();
  const { error } = await supabase.rpc("attach_business_trust_document", {
    p_request_id: input.requestId, p_storage_path: input.storagePath, p_file_name: input.fileName.slice(-200),
    p_item_id: input.itemId || null, p_certificate: input.certificate ?? null,
  });
  if (error) {
    // Storage refuses this when another request still uses the file.
    if (input.uploaded) await supabase.storage.from("business-trust").remove([input.storagePath]);
    return { error: trustErrorMessage(trustErrorCode(error.message)) };
  }
  refresh(input.requestId);
  return {};
}

export async function removeTrustDocument(documentId: string, requestId: string): Promise<{ error?: string }> {
  if (!isUuid(documentId) || !isUuid(requestId)) return { error: trustErrorMessage("ERROR") };
  const supabase = await createClient();
  const { data: path, error } = await supabase.rpc("remove_business_trust_document", { p_document_id: documentId });
  if (error) return { error: trustErrorMessage(trustErrorCode(error.message)) };
  if (typeof path === "string") await supabase.storage.from("business-trust").remove([path]);
  refresh(requestId);
  return {};
}

export async function requestFreeConfiguration(formData: FormData): Promise<{ success?: boolean; error?: string }> {
  const { supabase } = await requireNormalAccount();
  const serviceId = text(formData, "serviceId");
  const businessId = text(formData, "businessId");
  if (!isUuid(serviceId) || !isUuid(businessId)) return { error: trustErrorMessage("ERROR") };
  const { error } = await supabase.rpc("request_free_configuration_service", { p_service_id: serviceId, p_business_id: businessId, p_notes: text(formData, "notes") });
  if (error) return { error: trustErrorMessage(trustErrorCode(error.message)) };
  revalidatePath("/dashboard/servicos");
  revalidatePath("/dashboard/admin");
  return { success: true };
}
