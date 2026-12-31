"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { canManageBusiness } from "@/lib/businesses/permissions";
import { createServiceRoleClient } from "@/lib/supabase/service-role";
import { randomBytes } from "node:crypto";
import { createMpesaClient, type MpesaConfig } from "@/lib/payments/mpesa-client";

const text = (v: FormDataEntryValue | null) => (typeof v === "string" ? v.trim() : "");

async function loadMpesaConfig(privileged: ReturnType<typeof createServiceRoleClient>): Promise<MpesaConfig> {
  const { data, error } = await privileged.rpc("get_mpesa_gateway_runtime_config");
  if (error || !data || typeof data !== "object") throw new Error("MPESA_CONFIGURATION_UNAVAILABLE");
  const value = data as Record<string, unknown>;
  return {
    apiKey: String(value.api_key ?? ""),
    publicKey: String(value.public_key ?? ""),
    baseUrl: String(value.api_base_url ?? ""),
    origin: String(value.origin ?? ""),
    c2bPort: String(value.c2b_port ?? ""),
    statusPort: String(value.status_port ?? ""),
    serviceProviderCode: String(value.service_provider_code ?? ""),
    timeoutMs: Number(value.timeout_ms ?? 60000),
    c2bPath: String(value.c2b_path ?? ""),
    statusPath: String(value.status_path ?? ""),
    environment: value.environment === "production" ? "production" : "sandbox",
  };
}

/** Rules enforced by the database when the order is created. Nothing is charged when one applies. */
function serviceGuardMessage(message: string): string | null {
  if (message.includes("CONFIGURATION_IS_FREE")) return "Esta configuração não tem custo para a empresa escolhida. Peça-a sem pagamento.";
  if (message.includes("TRUST_REQUEST_REQUIRED")) return "Este serviço é pedido em Verificação e dossiers.";
  if (message.includes("TRUST_STATUS_REQUIRED")) return "O dossier de concurso exige que a empresa esteja verificada ou certificada.";
  if (message.includes("TRUST_REQUEST_NOT_PAYABLE")) return "Este pedido já não aguarda pagamento. Actualize a página.";
  return null;
}

const MPESA_TERMINAL_FAILURES = new Set([
  "INS-1", "INS-2", "INS-4", "INS-5", "INS-6", "INS-13", "INS-14", "INS-15",
  "INS-17", "INS-18", "INS-19", "INS-20", "INS-21", "INS-22",
  "INS-2006", "INS-2051", "INS-995", "INS-996", "INS-23",
]);

async function submitMpesaServiceCharge(input: {
  privileged: ReturnType<typeof createServiceRoleClient>;
  config: MpesaConfig;
  paymentId: string;
  paymentReference: string;
  thirdPartyReference: string;
  transactionReference: string;
  customerMsisdn: string;
  amount: number;
}): Promise<"settled" | "pending" | "failed"> {
  const client = createMpesaClient(input.config);
  let response: Awaited<ReturnType<typeof client.initiateC2B>> | null = null;
  let responseCode = "";
  try {
    for (let attempt = 1; attempt <= 3; attempt += 1) {
      response = await client.initiateC2B({
        transactionReference: input.transactionReference,
        customerMsisdn: input.customerMsisdn,
        amount: input.amount.toFixed(2),
        thirdPartyReference: input.thirdPartyReference,
        serviceProviderCode: input.config.serviceProviderCode,
      });
      responseCode = String(response.output_ResponseCode ?? "").trim().toUpperCase();
      if (responseCode !== "INS-16" || attempt === 3) break;
      await new Promise((resolve) => setTimeout(resolve, 500));
    }
  } catch {
    await input.privileged.from("financial_payments").update({
      mpesa_response_code: "OUTCOME_UNKNOWN",
      mpesa_response_desc: "Provider response unavailable; reconciliation required.",
    }).eq("id", input.paymentId);
    return "pending";
  }

  const rawId = String(response?.output_TransactionID ?? "").trim();
  const transactionId = rawId && rawId.toUpperCase() !== "N/A" ? rawId : null;
  const conversationId = String(response?.output_ConversationID ?? "") || null;
  const state = responseCode === "INS-0" && transactionId ? "INS-0"
    : responseCode === "INS-9" || responseCode === "INS-10" || !responseCode
      || (responseCode === "INS-0" && !transactionId) ? "OUTCOME_UNKNOWN" : responseCode;

  const { error: persistError } = await input.privileged.from("financial_payments").update({
    mpesa_conversation_id: conversationId,
    provider_transaction_id: transactionId,
    mpesa_response_code: state,
    mpesa_response_desc: String(response?.output_ResponseDesc ?? "").slice(0, 500) || null,
  }).eq("id", input.paymentId);
  if (persistError) return "pending";

  if (state === "INS-0" && transactionId) {
    const { error } = await input.privileged.rpc("confirm_mpesa_platform_service_payment", {
      p_payment_reference: input.paymentReference,
      p_provider_transaction_id: transactionId,
      p_amount_mzn: input.amount,
      p_currency: "MZN",
    });
    return error ? "pending" : "settled";
  }

  if (MPESA_TERMINAL_FAILURES.has(responseCode)) {
    const { error } = await input.privileged.rpc("fail_mpesa_platform_service_payment", {
      p_payment_reference: input.paymentReference,
      p_response_code: responseCode,
      p_response_desc: String(response?.output_ResponseDesc ?? "M-Pesa recusou o pedido.").slice(0, 500),
      p_failed_at: new Date().toISOString(),
    });
    return error ? "pending" : "failed";
  }
  return "pending";
}


export async function purchasePlatformService(formData: FormData) {
  const s = await createClient();
  const { data: { user } } = await s.auth.getUser();
  if (!user) redirect("/login");

  const serviceId = text(formData.get("serviceId"));
  const businessId = text(formData.get("businessId"));
  const method = text(formData.get("paymentMethod")) || "CREDITS";
  const purchaseKey = text(formData.get("purchaseKey"));
  if ((method === "CREDITS" || method === "MPESA") && !/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(purchaseKey)) {
    return { error: "Actualize a página e tente novamente." };
  }

  if (!serviceId || !businessId || !(await canManageBusiness(s, user.id, businessId))) {
    return { error: "Não tem autorização para esta contratação." };
  }

  const { data: service } = await s
    .from("platform_services")
    .select("id,name,price,currency,billing,default_term_days")
    .eq("id", serviceId)
    .eq("active", true)
    .maybeSingle();

  if (!service || service.price == null || Number(service.price) <= 0 || service.currency !== "MZN") {
    return { error: "Este serviço ainda não está disponível para contratação self-service." };
  }

  if (method === "CREDITS") {
    const { data, error } = await s.rpc("purchase_platform_service_with_credits", {
      p_service_id: serviceId,
      p_business_id: businessId,
      p_user_id: user.id,
      p_idempotency_key: purchaseKey,
    });

    if (error) {
      return {
        error: error.message.includes("INSUFFICIENT_CREDITS")
          ? "Créditos insuficientes."
          : error.message.includes("NO_WALLET")
            ? "Esta empresa ainda não tem carteira de créditos."
            : serviceGuardMessage(error.message) ?? "Não foi possível concluir a contratação.",
      };
    }

    revalidatePath("/dashboard/servicos");
    revalidatePath("/dashboard/financeiro");
    revalidatePath("/dashboard/monetizacao/creditos");
    revalidatePath("/dashboard/confianca", "layout");
    return { success: true, orderId: String(data) };
  }

  if (method !== "MPESA") return { error: "Meio de pagamento não suportado." };

  const customerMsisdn = text(formData.get("customerMsisdn"));
  if (!/^2588[45][0-9]{7}$/.test(customerMsisdn)) {
    return { error: "Introduza um número M-Pesa moçambicano válido no formato 258XXXXXXXXX." };
  }

  let mpesaConfig: MpesaConfig;
  let privileged: ReturnType<typeof createServiceRoleClient>;
  try {
    privileged = createServiceRoleClient();
    mpesaConfig = await loadMpesaConfig(privileged);
  } catch {
    return { error: "A configuração M-Pesa ainda não está completa ou disponível. Contacte o suporte." };
  }

  const { error: profileUpdateError } = await s
    .from("user_payment_settings")
    .upsert({ user_id: user.id, mpesa_msisdn: customerMsisdn }, { onConflict: "user_id" });
  if (profileUpdateError) {
    return { error: "Não foi possível guardar o número M-Pesa na sua conta." };
  }

  const { data: pendingOrder, error: pendingOrderError } = await s.rpc("create_mpesa_platform_service_order", {
    p_service_id: serviceId,
    p_business_id: businessId,
    p_user_id: user.id,
    p_idempotency_key: purchaseKey,
  });
  if (pendingOrderError || !pendingOrder?.order_id || !pendingOrder?.payment_id || !pendingOrder?.reference) {
    return { error: pendingOrderError?.message.includes("FORBIDDEN")
      ? "Não tem autorização para esta contratação."
      : serviceGuardMessage(pendingOrderError?.message ?? "") ?? "Não foi possível registar a contratação M-Pesa." };
  }

  const orderId = String(pendingOrder.order_id);
  // Never issue a second charge for an idempotency key already registered.
  if (pendingOrder.already_exists) {
    revalidatePath("/dashboard/financeiro");
    return { success: true, orderId, pending: true };
  }

  const thirdPartyReference = "ME" + randomBytes(9).toString("hex");
  const transactionReference = "SVC" + orderId.replace(/-/g, "").slice(-17);

  const { data: payment, error: paymentUpdateError } = await privileged
    .from("financial_payments")
    .update({
      mpesa_customer_msisdn: customerMsisdn,
      mpesa_third_party_reference: thirdPartyReference,
      mpesa_transaction_reference: transactionReference,
      mpesa_requested_at: new Date().toISOString(),
      mpesa_response_code: "REQUESTING",
    })
    .eq("id", String(pendingOrder.payment_id))
    .eq("user_id", user.id)
    .eq("reference", String(pendingOrder.reference))
    .eq("method", "MPESA")
    .eq("status", "PENDING")
    .select("id")
    .maybeSingle();

  if (paymentUpdateError || !payment) {
    return { error: "Não foi possível preparar o pedido M-Pesa. Contacte o suporte antes de tentar novamente." };
  }

  const outcome = await submitMpesaServiceCharge({
    privileged, config: mpesaConfig, paymentId: payment.id,
    paymentReference: String(pendingOrder.reference), thirdPartyReference,
    transactionReference, customerMsisdn, amount: Number(service.price),
  });
  revalidatePath("/dashboard/servicos");
  revalidatePath("/dashboard/financeiro");
  revalidatePath("/dashboard/confianca", "layout");
  if (outcome === "failed") return { error: "O pagamento M-Pesa foi recusado. Pode seleccionar outro meio de pagamento." };
  return { success: true, orderId, pending: outcome !== "settled" };
}


export async function retryMpesaServicePayment(formData: FormData): Promise<void> {
  const s = await createClient();
  const { data: { user } } = await s.auth.getUser();
  if (!user) redirect("/login");
  const paymentId = text(formData.get("paymentId"));
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(paymentId)) {
    redirect("/dashboard/financeiro");
  }
  const { data: payment } = await s.from("financial_payments")
    .select("id,business_id,reference,status,amount_mzn,currency,provider_transaction_id,mpesa_third_party_reference,mpesa_transaction_reference,mpesa_customer_msisdn,mpesa_response_code")
    .eq("id", paymentId).eq("method", "MPESA").maybeSingle();
  if (!payment || !payment.business_id || payment.status !== "PENDING"
      || payment.provider_transaction_id
      || !["OUTCOME_UNKNOWN","INS-9","INS-10"].includes(payment.mpesa_response_code ?? "")
      || !payment.mpesa_third_party_reference || !payment.mpesa_customer_msisdn
      || !(await canManageBusiness(s, user.id, payment.business_id))) {
    redirect("/dashboard/financeiro");
  }

  let privileged: ReturnType<typeof createServiceRoleClient>;
  let config: MpesaConfig;
  try {
    privileged = createServiceRoleClient();
    config = await loadMpesaConfig(privileged);
  } catch {
    redirect("/dashboard/financeiro");
  }
  const transactionReference = payment.mpesa_transaction_reference
    || "SVC" + payment.reference.replace(/^SERVICE:/, "").replace(/-/g, "").slice(-17);
  if (!/^[A-Za-z0-9]{1,20}$/.test(transactionReference)
      || !/^[A-Za-z0-9]{1,20}$/.test(payment.mpesa_third_party_reference)) {
    redirect("/dashboard/financeiro");
  }

  const { data: claimed, error: claimError } = await privileged.from("financial_payments")
    .update({
      mpesa_transaction_reference: transactionReference,
      mpesa_response_code: "REQUESTING",
      mpesa_requested_at: new Date().toISOString(),
    })
    .eq("id", paymentId).eq("status", "PENDING")
    .in("mpesa_response_code", ["OUTCOME_UNKNOWN","INS-9","INS-10"])
    .is("provider_transaction_id", null)
    .select("id").maybeSingle();
  if (claimError || !claimed) redirect("/dashboard/financeiro");

  await submitMpesaServiceCharge({
    privileged, config, paymentId,
    paymentReference: payment.reference,
    thirdPartyReference: payment.mpesa_third_party_reference,
    transactionReference,
    customerMsisdn: payment.mpesa_customer_msisdn,
    amount: Number(payment.amount_mzn),
  });
  revalidatePath("/dashboard/servicos");
  revalidatePath("/dashboard/financeiro");
  redirect("/dashboard/financeiro");
}

export async function reconcileMpesaServicePayment(formData: FormData) {
  const s = await createClient();
  const { data: { user } } = await s.auth.getUser();
  if (!user) redirect("/login");

  const paymentId = text(formData.get("paymentId"));
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(paymentId)) {
    redirect("/dashboard/financeiro");
  }

  const { data: visiblePayment } = await s
    .from("financial_payments")
    .select("id,business_id,reference,method,status,amount_mzn,currency,provider_transaction_id,mpesa_third_party_reference,mpesa_conversation_id")
    .eq("id", paymentId)
    .eq("method", "MPESA")
    .maybeSingle();

  if (!visiblePayment || !visiblePayment.business_id
      || !visiblePayment.reference?.startsWith("SERVICE:")
      || !(await canManageBusiness(s, user.id, visiblePayment.business_id))) {
    redirect("/dashboard/financeiro");
  }
  if (visiblePayment.status !== "PENDING" || !visiblePayment.mpesa_third_party_reference) {
    revalidatePath("/dashboard/financeiro");
    redirect("/dashboard/financeiro");
  }

  let config: MpesaConfig;
  let privileged: ReturnType<typeof createServiceRoleClient>;
  try {
    privileged = createServiceRoleClient();
    config = await loadMpesaConfig(privileged);
  } catch {
    redirect("/dashboard/financeiro");
  }

  // Callback payloads are not authenticated by the supplied provider guide.
  // Use their TransactionID only as a query candidate; the authenticated
  // Query Transaction Status response remains the settlement authority.
  const { data: callback } = await privileged.rpc("get_mpesa_gateway_callback_for_reference", {
    p_third_party_reference: visiblePayment.mpesa_third_party_reference,
  });
  const callbackTransactionId = callback && typeof callback.provider_transaction_id === "string"
    ? callback.provider_transaction_id : null;
  const queryReference = visiblePayment.provider_transaction_id || callbackTransactionId;
  if (!queryReference) {
    revalidatePath("/dashboard/financeiro");
    redirect("/dashboard/financeiro");
  }

  let response: Awaited<ReturnType<ReturnType<typeof createMpesaClient>["queryTransactionStatus"]>> | null = null;
  try {
    response = await createMpesaClient(config).queryTransactionStatus({
      thirdPartyReference: visiblePayment.mpesa_third_party_reference,
      queryReference,
      serviceProviderCode: config.serviceProviderCode,
    });
  } catch {
    // Read-only lookup failed; keep the original payment state unchanged.
  }

  if (response) {
    const returnedReference = response.output_ThirdPartyReference?.trim();
    const transactionStatus = response.output_ResponseTransactionStatus;
    const validStatuses = new Set(["Completed", "Cancelled", "Expired", "N/A"]);
    const returnedTransactionId = response.output_TransactionID || null;
    const transactionIdMatches = !callbackTransactionId || !returnedTransactionId || callbackTransactionId === returnedTransactionId;
    const providerTransactionId = callbackTransactionId || returnedTransactionId || visiblePayment.provider_transaction_id;
    const callbackConversationMatches = !callback
      || typeof callback.original_conversation_id !== "string"
      || callback.original_conversation_id === response.output_ConversationID;
    if (returnedReference === visiblePayment.mpesa_third_party_reference
        && transactionIdMatches
        && response.output_ConversationID
        && callbackConversationMatches
        && (!visiblePayment.mpesa_conversation_id || visiblePayment.mpesa_conversation_id === response.output_ConversationID)
        && transactionStatus && validStatuses.has(transactionStatus)) {
      await privileged.rpc("record_mpesa_platform_service_status", {
        p_payment_reference: visiblePayment.reference,
        p_third_party_reference: visiblePayment.mpesa_third_party_reference,
        p_conversation_id: response.output_ConversationID,
        p_transaction_status: transactionStatus,
        p_response_code: response.output_ResponseCode || "UNKNOWN",
        p_response_desc: String(response.output_ResponseDesc || "Consulta de estado recebida sem descrição do fornecedor.").slice(0, 500),
        p_checked_at: new Date().toISOString(),
      });

      if (transactionStatus === "Completed" && response.output_ResponseCode === "INS-0" && providerTransactionId) {
        const { data: settled, error: settlementError } = await privileged.rpc("confirm_mpesa_platform_service_payment", {
          p_payment_reference: visiblePayment.reference,
          p_provider_transaction_id: providerTransactionId,
          p_amount_mzn: Number(visiblePayment.amount_mzn),
          p_currency: visiblePayment.currency,
        });
        if (!settlementError && settled) {
          if (callbackTransactionId) {
            await privileged.rpc("mark_mpesa_gateway_callback_reconciled", {
              p_provider_transaction_id: callbackTransactionId,
            });
          }
        }
      }
    }
  }

  revalidatePath("/dashboard/financeiro");
  redirect("/dashboard/financeiro");
}

export async function adminCancelPlatformServiceOrder(formData: FormData): Promise<void> {
  const s = await createClient();
  const { data: { user } } = await s.auth.getUser();
  if (!user) redirect("/login");
  const orderId = text(formData.get("orderId"));
  const reason = text(formData.get("reason"));
  const refundReference = text(formData.get("refundReference")) || null;
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(orderId) || reason.length < 8 || reason.length > 1000) {
    redirect("/dashboard/admin/monetizacao/servicos?resultado=invalid");
  }
  const { error } = await s.rpc("admin_cancel_platform_service_order", {
    p_order_id: orderId,
    p_reason: reason,
    p_external_refund_reference: refundReference,
  });
  if (error) {
    const known = ["FORBIDDEN","COMPLETED_ORDER_NOT_REVERSIBLE","ORDER_ALREADY_CANCELLED","FAILED_ORDER_NOT_CANCELLABLE","EXTERNAL_REFUND_REFERENCE_REQUIRED","ORDER_ALREADY_ADJUSTED"];
    const code = known.find(key => error.message.includes(key)) || "FAILED";
    redirect("/dashboard/admin/monetizacao/servicos?resultado=" + code);
  }
  revalidatePath("/dashboard/admin/monetizacao/servicos");
  revalidatePath("/dashboard/servicos");
  revalidatePath("/dashboard/financeiro");
  revalidatePath("/dashboard/monetizacao/creditos");
  redirect("/dashboard/admin/monetizacao/servicos?resultado=success");
}
