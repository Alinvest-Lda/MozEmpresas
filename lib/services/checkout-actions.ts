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
    timeoutMs: Number(value.timeout_ms ?? 15000),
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
  if (!/^2588[2-9][0-9]{7}$/.test(customerMsisdn)) {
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

  try {
    const response = await createMpesaClient(mpesaConfig).initiateC2B({
      transactionReference,
      customerMsisdn,
      amount: Number(service.price).toFixed(2),
      thirdPartyReference,
      serviceProviderCode: mpesaConfig.serviceProviderCode,
    });

    const { error: responseUpdateError } = await privileged
      .from("financial_payments")
      .update({
        mpesa_conversation_id: response.output_ConversationID || null,
        provider_transaction_id: response.output_TransactionID || null,
        mpesa_response_code: response.output_ResponseCode || "RESPONSE_RECEIVED",
        mpesa_response_desc: response.output_ResponseDesc || null,
      })
      .eq("id", payment.id);

    if (responseUpdateError) {
      // The request may have reached Vodacom. Do not retry or mark as paid.
      return { success: true, orderId, pending: true };
    }
  } catch {
    // A timeout/network failure is ambiguous: the provider may have received it.
    // Keep the order pending and require a status reconciliation before any retry.
    await privileged.from("financial_payments")
      .update({ mpesa_response_code: "OUTCOME_UNKNOWN", mpesa_response_desc: "A resposta do pedido não foi recebida; reconciliação necessária." })
      .eq("id", payment.id);
    return { success: true, orderId, pending: true };
  }

  revalidatePath("/dashboard/servicos");
  revalidatePath("/dashboard/financeiro");
  return { success: true, orderId, pending: true };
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
  const queryReference = visiblePayment.provider_transaction_id
    || callbackTransactionId
    || visiblePayment.mpesa_conversation_id
    || visiblePayment.mpesa_third_party_reference;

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
    const providerTransactionId = callbackTransactionId || response.output_TransactionID || visiblePayment.provider_transaction_id;
    const callbackConversationMatches = !callback
      || typeof callback.original_conversation_id !== "string"
      || callback.original_conversation_id === response.output_ConversationID;
    if (returnedReference === visiblePayment.mpesa_third_party_reference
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
        p_response_desc: response.output_ResponseDesc || "Consulta de estado recebida sem descrição do fornecedor.",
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
