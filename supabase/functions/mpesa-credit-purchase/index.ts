import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
import { Buffer } from "node:buffer";
import { constants, createPublicKey, publicEncrypt } from "node:crypto";

const PROJECT_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const admin = createClient(PROJECT_URL, SERVICE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});

type GatewayConfig = {
  apiKey: string; publicKey: string; baseUrl: URL; origin: string;
  c2bPort: string; statusPort: string; c2bPath: string; statusPath: string;
  serviceProviderCode: string; timeoutMs: number; testMsisdn: string; production: boolean;
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });
}

function bearerToken(apiKey: string, publicKeyBase64: string): string {
  if (apiKey.length !== 32) throw new Error("M-Pesa API Key configuration is invalid.");
  const normalized = publicKeyBase64.replace(/-----(?:BEGIN|END)\s*PUBLIC\s*KEY-----|\s+/g, "");
  const der = Buffer.from(normalized, "base64");
  const key = createPublicKey({ key: der, format: "der", type: "spki" });
  if (key.asymmetricKeyType !== "rsa" || key.asymmetricKeyDetails?.modulusLength !== 4096) {
    throw new Error("M-Pesa RSA public key configuration is invalid.");
  }
  return publicEncrypt({ key, padding: constants.RSA_PKCS1_PADDING }, Buffer.from(apiKey, "utf8")).toString("base64");
}

/** The Auth service already validated the token; a verified second step requires its level. */
function secondFactorPending(token: string, user: { factors?: Array<{ status: string }> }) {
  if (!user.factors?.some((factor) => factor.status === "verified")) return false;
  try {
    return JSON.parse(Buffer.from(token.split(".")[1], "base64url").toString("utf8")).aal !== "aal2";
  } catch {
    return true;
  }
}

async function authenticatedUser(req: Request) {
  const authorization = req.headers.get("authorization") ?? "";
  if (!authorization.startsWith("Bearer ") || !ANON_KEY) return null;
  const token = authorization.slice(7);
  const userClient = createClient(PROJECT_URL, ANON_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: authorization } },
  });
  const { data, error } = await userClient.auth.getUser(token);
  return error || !data.user || secondFactorPending(token, data.user) ? null : data.user;
}

async function canManageBusiness(userId: string, businessId: string) {
  const { data: business, error: businessError } = await admin
    .from("businesses").select("id,owner_id").eq("id", businessId).is("archived_at", null).maybeSingle();
  if (businessError || !business) return false;
  if (business.owner_id === userId) return true;
  const { data: membership, error: membershipError } = await admin
    .from("business_members").select("business_id")
    .eq("business_id", businessId).eq("user_id", userId)
    .in("role", ["owner", "admin", "operator"]).maybeSingle();
  return !membershipError && Boolean(membership);
}

async function loadConfig(): Promise<GatewayConfig> {
  const { data, error } = await admin.rpc("get_mpesa_gateway_runtime_config");
  if (error || !data) throw new Error("MPESA_NOT_CONFIGURED");
  const cfg = data as Record<string, unknown>;
  // The Super Admin opens production by saving its configuration, the same
  // decision that opens service payments. Each environment has one host.
  const host = cfg.environment === "production" ? "api.vm.co.mz" : cfg.environment === "sandbox" ? "api.sandbox.vm.co.mz" : "";
  const baseUrl = new URL(String(cfg.api_base_url ?? ""));
  if (!host || baseUrl.hostname !== host || baseUrl.protocol !== "https:") {
    throw new Error("MPESA_GATEWAY_HOST_MISMATCH");
  }
  const apiKey = String(cfg.api_key ?? "");
  const publicKey = String(cfg.public_key ?? "");
  const origin = "*";
  const c2bPort = String(cfg.c2b_port ?? "");
  const statusPort = String(cfg.status_port ?? "");
  const serviceProviderCode = String(cfg.service_provider_code ?? "");
  const c2bPath = String(cfg.c2b_path ?? "");
  const statusPath = String(cfg.status_path ?? "");
  const timeoutMs = Number(cfg.timeout_ms ?? 60000);
  if (apiKey.length !== 32 || !publicKey || !origin || !/^\d{1,12}$/.test(serviceProviderCode)
    || !/^\d{1,5}$/.test(c2bPort) || !/^\d{1,5}$/.test(statusPort)
    || !/^\/[A-Za-z0-9/_-]+\/$/.test(c2bPath) || !/^\/[A-Za-z0-9/_-]+\/$/.test(statusPath)
    || !Number.isInteger(timeoutMs) || timeoutMs < 3000 || timeoutMs > 60000) {
    throw new Error("MPESA_CONFIGURATION_INVALID");
  }
  // Validate the RSA material before reserving the one-shot C2B attempt.
  bearerToken(apiKey, publicKey);
  return { production: cfg.environment === "production", apiKey, publicKey, baseUrl, origin, c2bPort, statusPort, c2bPath, statusPath, serviceProviderCode, timeoutMs,
    testMsisdn: cfg.sandbox_test_enabled === true ? String(cfg.sandbox_test_msisdn ?? "") : "" };
}

async function providerRequest(cfg: GatewayConfig, path: string, port: string, method: "GET" | "POST", payload: Record<string, string>) {
  const url = new URL(cfg.baseUrl);
  url.port = port;
  url.pathname = path;
  if (method === "GET") {
    for (const [key, value] of Object.entries(payload)) url.searchParams.set(key, value);
  }
  let response: Response;
  try {
    response = await fetch(url, {
      method,
      headers: {
        authorization: "Bearer " + bearerToken(cfg.apiKey, cfg.publicKey),
        "content-type": "application/json",
        accept: "application/json",
        origin: cfg.origin,
      },
      ...(method === "POST" ? { body: JSON.stringify(payload) } : {}),
      signal: AbortSignal.timeout(cfg.timeoutMs),
      redirect: "manual",
    });
  } catch {
    throw new Error("MPESA_OUTCOME_UNKNOWN");
  }
  const raw = await response.text();
  let result: Record<string, unknown>;
  try {
    const parsed: unknown = raw ? JSON.parse(raw) : {};
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) throw new Error("invalid");
    result = parsed as Record<string, unknown>;
  } catch {
    throw new Error("MPESA_INVALID_RESPONSE");
  }
  if (!response.ok && typeof result.output_ResponseCode !== "string") throw new Error("MPESA_PROVIDER_HTTP_" + response.status);
  return result;
}

async function loadRequest(requestId: string) {
  const { data, error } = await admin.from("credit_purchase_requests")
    .select("id,business_id,requester_user_id,status,payment_method,payment_reference,amount_mzn,provider_transaction_id,mpesa_msisdn,mpesa_service_provider_code,mpesa_conversation_id,mpesa_attempt_state")
    .eq("id", requestId).maybeSingle();
  if (error || !data) throw new Error("CREDIT_PURCHASE_NOT_FOUND");
  return data;
}

async function initiate(requestId: string, msisdn: string, userId: string) {
  if (!/^2588[45][0-9]{7}$/.test(msisdn)) return json({ error: "INVALID_MSISDN" }, 400);
  const request = await loadRequest(requestId);
  if (!await canManageBusiness(userId, request.business_id)) return json({ error: "FORBIDDEN" }, 403);
  if (request.payment_method !== "MPESA" || request.status !== "PAYMENT_PENDING") {
    return json({ error: "CREDIT_PURCHASE_NOT_PAYABLE" }, 409);
  }
  const cfg = await loadConfig();
  // Sandbox moves no money: only the authorised test number may obtain credits.
  if (!cfg.production && (!cfg.testMsisdn || msisdn !== cfg.testMsisdn)) return json({ error: "MPESA_SANDBOX_TEST_NUMBER_ONLY" }, 403);
  const { data: reservation, error: reserveError } = await admin.rpc("begin_mpesa_credit_purchase", {
    p_request_id: requestId,
    p_msisdn: msisdn,
    p_service_provider_code: cfg.serviceProviderCode,
  });
  if (reserveError) return json({ error: reserveError.message }, 409);
  if (!reservation?.started) {
    return json({
      result: "already_started",
      attempt_state: reservation?.attempt_state ?? request.mpesa_attempt_state,
      payment_reference: request.payment_reference,
    }, 409);
  }

  try {
    const paymentReference = String(reservation.payment_reference);
    if (!/^[A-Za-z0-9]{1,20}$/.test(paymentReference)) {
      await admin.rpc("finish_mpesa_credit_purchase_initiation", {
        p_request_id: requestId, p_attempt_state: "REJECTED", p_conversation_id: "",
        p_provider_transaction_id: "", p_response_code: "INVALID_REFERENCE",
        p_response_desc: "Payment reference must be alphanumeric and at most 20 characters.",
      });
      return json({ error: "MPESA_REFERENCE_INVALID" }, 409);
    }
    const payload = {
      input_TransactionReference: paymentReference,
      input_CustomerMSISDN: msisdn,
      input_Amount: Number(reservation.amount_mzn).toFixed(2),
      input_ThirdPartyReference: paymentReference,
      input_ServiceProviderCode: cfg.serviceProviderCode,
    };
    let result: Record<string, unknown> = {};
    let responseCode = "";
    for (let attempt = 1; attempt <= 3; attempt += 1) {
      result = await providerRequest(cfg, cfg.c2bPath, cfg.c2bPort, "POST", payload);
      responseCode = String(result.output_ResponseCode ?? "").trim().toUpperCase();
      if (responseCode !== "INS-16" || attempt === 3) break;
      await new Promise((resolve) => setTimeout(resolve, 500));
    }
    const rawTransactionId = String(result.output_TransactionID ?? "").trim();
    const providerTransactionId = rawTransactionId && rawTransactionId.toUpperCase() !== "N/A"
      ? rawTransactionId : "";
    const conversationId = String(result.output_ConversationID ?? "");
    const responseDescription = String(result.output_ResponseDesc ?? "");
    const declinedCodes = new Set([
      "INS-2", "INS-4", "INS-5", "INS-6", "INS-13", "INS-14", "INS-15",
      "INS-17", "INS-18", "INS-19", "INS-20", "INS-21", "INS-22",
      "INS-2006", "INS-2051", "INS-995", "INS-996", "INS-1", "INS-23",
    ]);
    const attemptState = responseCode === "INS-0" && providerTransactionId
      ? "ACCEPTED"
      : responseCode === "INS-9" || responseCode === "INS-10" || !responseCode
        || (responseCode === "INS-0" && !providerTransactionId)
        ? "UNKNOWN"
        : declinedCodes.has(responseCode) || responseCode === "INS-16" ? "REJECTED" : "UNKNOWN";
    const { data: finished, error: finishError } = await admin.rpc("finish_mpesa_credit_purchase_initiation", {
      p_request_id: requestId,
      p_attempt_state: attemptState,
      p_conversation_id: conversationId,
      p_provider_transaction_id: providerTransactionId,
      p_response_code: responseCode,
      p_response_desc: responseDescription,
    });
    if (finishError) return json({ error: "MPESA_RESULT_PERSISTENCE_PENDING", payment_reference: paymentReference }, 503);
    if (attemptState === "ACCEPTED" && finished?.settled === true) {
      return json({ result: "payment_confirmed", attempt_state: "COMPLETED", payment_reference: paymentReference,
        provider_transaction_id: providerTransactionId });
    }
    if (attemptState === "UNKNOWN") {
      return json({ result: "unknown_outcome_do_not_retry", attempt_state: "UNKNOWN",
        payment_reference: paymentReference, response_code: responseCode || null,
        message: "O resultado do pedido é incerto. Consulte o estado antes de qualquer nova tentativa." }, 202);
    }
    return json({ result: "gateway_rejected_request", attempt_state: "REJECTED",
      payment_reference: paymentReference, response_code: responseCode,
    }, 422);
  } catch (error) {
    await admin.rpc("finish_mpesa_credit_purchase_initiation", {
      p_request_id: requestId,
      p_attempt_state: "UNKNOWN",
      p_conversation_id: "",
      p_provider_transaction_id: "",
      p_response_code: "UNKNOWN",
      p_response_desc: error instanceof Error ? error.message.slice(0, 500) : "Unknown provider outcome",
    });
    return json({
      result: "unknown_outcome_do_not_retry",
      payment_reference: reservation.payment_reference,
      message: "O resultado do pedido é incerto. Consulte o estado antes de qualquer nova tentativa.",
    }, 502);
  }
}

async function reconcile(requestId: string, userId: string) {
  const request = await loadRequest(requestId);
  if (!await canManageBusiness(userId, request.business_id)) return json({ error: "FORBIDDEN" }, 403);
  if (request.payment_method !== "MPESA") return json({ error: "CREDIT_PURCHASE_PAYMENT_METHOD_MISMATCH" }, 409);
  if (request.status === "PAID") {
    if (request.provider_transaction_id) {
      await admin.rpc("mark_mpesa_gateway_callback_reconciled", {
        p_provider_transaction_id: request.provider_transaction_id,
      });
    }
    return json({ result: "already_settled", request_id: requestId });
  }
  if (request.status !== "PAYMENT_PENDING"
    || !["ACCEPTED", "UNKNOWN", "REQUESTING"].includes(request.mpesa_attempt_state ?? "")) {
    return json({ error: "CREDIT_PURCHASE_NOT_RECONCILABLE", attempt_state: request.mpesa_attempt_state }, 409);
  }

  const cfg = await loadConfig();
  if (request.mpesa_service_provider_code !== cfg.serviceProviderCode) {
    return json({ error: "MPESA_SHORTCODE_CHANGED_CONTACT_SUPPORT" }, 409);
  }

  let queryReference = String(request.provider_transaction_id ?? "");
  let callbackTransactionId = "";
  const { data: callback } = await admin.rpc("get_mpesa_gateway_callback_for_reference", {
    p_third_party_reference: request.payment_reference,
  });
  const callbackConversationId = String(callback?.original_conversation_id ?? "");
  const callbackMatchesRequest = Boolean(callback?.provider_transaction_id)
    && (!request.mpesa_conversation_id || callbackConversationId === request.mpesa_conversation_id);
  if (!queryReference && callbackMatchesRequest) {
    callbackTransactionId = String(callback.provider_transaction_id);
    queryReference = callbackTransactionId;
  }
  const expectedConversationId = request.mpesa_conversation_id || (callbackMatchesRequest ? callbackConversationId : "");
  if (!queryReference) {
    return json({ result: "pending_transaction_id_unavailable", request_id: requestId,
      message: "Ainda não existe TransactionID verificável para consultar. O pedido permanece pendente." }, 202);
  }

  const result = await providerRequest(cfg, cfg.statusPath, cfg.statusPort, "GET", {
    input_ThirdPartyReference: String(request.payment_reference),
    input_QueryReference: queryReference,
    input_ServiceProviderCode: cfg.serviceProviderCode,
  });
  const returnedReference = String(result.output_ThirdPartyReference ?? "");
  if (returnedReference !== request.payment_reference) {
    return json({ error: "MPESA_REFERENCE_MISMATCH", settlement_applied: false }, 409);
  }
  const returnedConversationId = String(result.output_ConversationID ?? "");
  if (expectedConversationId && returnedConversationId
    && returnedConversationId !== expectedConversationId) {
    return json({ error: "MPESA_CONVERSATION_ID_MISMATCH", settlement_applied: false }, 409);
  }

  const transactionStatus = String(result.output_ResponseTransactionStatus ?? "N/A");
  const responseCode = String(result.output_ResponseCode ?? "");
  // The Query Transaction Status response may omit output_TransactionID.
  // When the query itself used a callback TransactionID, the authenticated
  // provider response for this exact ThirdPartyReference validates that ID.
  const returnedTransactionId = String(result.output_TransactionID ?? "");
  if (callbackTransactionId && returnedTransactionId && returnedTransactionId !== callbackTransactionId) {
    return json({ error: "MPESA_TRANSACTION_ID_MISMATCH", settlement_applied: false }, 409);
  }
  const providerTransactionId = returnedTransactionId
    || (queryReference !== request.payment_reference ? queryReference : "");
  const checkedAt = new Date().toISOString();
  const { data: reconciliation, error: reconcileError } = await admin.rpc("reconcile_mpesa_credit_purchase", {
    p_request_id: requestId,
    p_returned_third_party_reference: returnedReference,
    p_provider_transaction_id: providerTransactionId,
    p_transaction_status: transactionStatus,
    p_response_code: responseCode,
    p_response_desc: String(result.output_ResponseDesc ?? ""),
    p_checked_at: checkedAt,
    p_payload: {
      source: "authenticated_query_transaction_status",
      transaction_status: transactionStatus,
      response_code: responseCode,
      third_party_reference: returnedReference,
      provider_transaction_id: providerTransactionId || null,
      checked_at: checkedAt,
    },
  });
  if (reconcileError) return json({ error: reconcileError.message, settlement_applied: false }, 409);
  if (reconciliation?.settled && providerTransactionId) {
    await admin.rpc("mark_mpesa_gateway_callback_reconciled", {
      p_provider_transaction_id: providerTransactionId,
    });
  }
  return json({
    result: reconciliation?.settled ? "settled" : reconciliation?.terminal ? "terminal" : "pending",
    request_id: requestId,
    attempt_state: transactionStatus,
    settlement: reconciliation,
    response_code: responseCode,
    response_description: String(result.output_ResponseDesc ?? ""),
  });
}

export async function handler(req: Request): Promise<Response> {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const user = await authenticatedUser(req);
    if (!user) return json({ error: "Unauthorized" }, 401);
    const body: unknown = await req.json();
    if (!body || typeof body !== "object" || Array.isArray(body)) return json({ error: "Invalid request" }, 400);
    const input = body as Record<string, unknown>;
    const requestId = String(input.request_id ?? "");
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(requestId)) {
      return json({ error: "INVALID_REQUEST_ID" }, 400);
    }
    if (input.action === "initiate") return await initiate(requestId, String(input.msisdn ?? ""), user.id);
    if (input.action === "status") return await reconcile(requestId, user.id);
    return json({ error: "Unsupported action" }, 400);
  } catch (error) {
    const message = error instanceof Error ? error.message : "Unexpected server error.";
    const status = message === "MPESA_NOT_CONFIGURED" || message === "MPESA_CREDIT_PURCHASE_SANDBOX_ONLY" ? 503 : 500;
    return json({ error: message }, status);
  }
}

if (Deno.env.get("MOZEMPRESAS_EDGE_HANDLER_TEST") !== "1") {
  Deno.serve(handler);
}

