import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const projectUrl = Deno.env.get("SUPABASE_URL")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const admin = createClient(projectUrl, serviceKey, {
  auth: { persistSession: false, autoRefreshToken: false },
});
const MAX_BODY_BYTES = 16 * 1024;

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });
}

function ack(originalConversationId: string, thirdPartyReference: string, code = "0", description = "Successfully Accepted Result") {
  return json({
    output_OriginalConversationID: originalConversationId,
    output_ResponseCode: code,
    output_ResponseDesc: description,
    output_ThirdPartyConversationID: thirdPartyReference,
  });
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const declaredLength = Number(req.headers.get("content-length") ?? 0);
  if (Number.isFinite(declaredLength) && declaredLength > MAX_BODY_BYTES) return json({ error: "Payload too large" }, 413);
  const raw = await req.text();
  if (new TextEncoder().encode(raw).byteLength > MAX_BODY_BYTES) return json({ error: "Payload too large" }, 413);

  let body: Record<string, unknown>;
  try {
    const parsed: unknown = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return json({ error: "Invalid callback" }, 400);
    body = parsed as Record<string, unknown>;
  } catch {
    return json({ error: "Invalid JSON" }, 400);
  }

  const originalConversationId = String(body.input_OriginalConversationID ?? "").trim();
  const thirdPartyReference = String(body.input_ThirdPartyReference ?? "").trim();
  const transactionId = String(body.input_TransactionID ?? "").trim();
  const resultCode = String(body.input_ResultCode ?? "").trim();
  const resultDescription = String(body.input_ResultDesc ?? "").trim();
  const transactionStatus = body.input_ResponseTransactionStatus == null
    ? null : String(body.input_ResponseTransactionStatus).trim();

  if (originalConversationId.length < 3 || originalConversationId.length > 160
    || thirdPartyReference.length < 1 || thirdPartyReference.length > 20
    || transactionId.length < 3 || transactionId.length > 160
    || resultCode.length < 1 || resultCode.length > 32
    || resultDescription.length > 500
    || (transactionStatus !== null && transactionStatus.length > 32)) {
    return ack(originalConversationId, thirdPartyReference, "1", "Invalid callback fields");
  }

  // The supplied Vodafone guide does not specify a callback signature. Treat
  // this request as untrusted notification only; never settle from this payload.
  const { data: payment, error: paymentError } = await admin
    .from("financial_payments")
    .select("id,reference,status,mpesa_conversation_id,mpesa_third_party_reference")
    .eq("method", "MPESA")
    .eq("mpesa_third_party_reference", thirdPartyReference)
    .maybeSingle();

  if (paymentError) return ack(originalConversationId, thirdPartyReference, "1", "Temporary receipt error");
  if (!payment) {
    // Credit-purchase callbacks are correlated separately. This receipt is
    // audit-only: it never settles the request or changes a wallet balance.
    const { data: creditRequest, error: creditError } = await admin
      .from("credit_purchase_requests")
      .select("id,status,payment_method,mpesa_attempt_state,mpesa_conversation_id")
      .eq("payment_method", "MPESA")
      .eq("payment_reference", thirdPartyReference)
      .maybeSingle();

    if (creditError) return ack(originalConversationId, thirdPartyReference, "1", "Temporary receipt error");
    if (!creditRequest || creditRequest.status !== "PAYMENT_PENDING"
      || !["ACCEPTED", "UNKNOWN", "REQUESTING"].includes(creditRequest.mpesa_attempt_state ?? "")
      || (creditRequest.mpesa_conversation_id
        && creditRequest.mpesa_conversation_id !== originalConversationId)) {
      return ack(originalConversationId, thirdPartyReference, "0", "Notification received; awaiting reconciliation");
    }

    const { error: creditCallbackError } = await admin.rpc("record_mpesa_gateway_callback", {
      p_original_conversation_id: originalConversationId,
      p_third_party_reference: thirdPartyReference,
      p_provider_transaction_id: transactionId,
      p_result_code: resultCode,
      p_result_description: resultDescription,
      p_response_transaction_status: transactionStatus,
    });
    if (creditCallbackError) {
      return ack(originalConversationId, thirdPartyReference, "1",
        creditCallbackError.message.includes("MPESA_CALLBACK_TRANSACTION_CONFLICT")
          ? "Transaction reference conflict" : "Unable to persist callback");
    }
    return ack(originalConversationId, thirdPartyReference);
  }

  if (payment.status !== "PENDING"
    || (payment.mpesa_conversation_id && payment.mpesa_conversation_id !== originalConversationId)) {
    return ack(originalConversationId, thirdPartyReference, "0", "Notification received; awaiting reconciliation");
  }

  const { error: recordError } = await admin.rpc("record_mpesa_gateway_callback", {
    p_original_conversation_id: originalConversationId,
    p_third_party_reference: thirdPartyReference,
    p_provider_transaction_id: transactionId,
    p_result_code: resultCode,
    p_result_description: resultDescription,
    p_response_transaction_status: transactionStatus,
  });
  if (recordError) {
    const conflict = recordError.message.includes("MPESA_CALLBACK_TRANSACTION_CONFLICT");
    return ack(originalConversationId, thirdPartyReference, conflict ? "1" : "1",
      conflict ? "Transaction reference conflict" : "Unable to persist callback");
  }

  return ack(originalConversationId, thirdPartyReference);
});
