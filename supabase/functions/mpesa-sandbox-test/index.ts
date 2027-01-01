import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
import { Buffer } from "node:buffer";
import { constants, createPublicKey, publicEncrypt } from "node:crypto";

const PROJECT_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const admin = createClient(PROJECT_URL, SERVICE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });
}

function bearerToken(apiKey: string, publicKeyBase64: string): string {
  if (apiKey.length !== 32) throw new Error("Invalid M-Pesa API key configuration.");
  const normalized = publicKeyBase64.replace(/-----(?:BEGIN|END)\s*PUBLIC\s*KEY-----|\s+/g, "");
  const der = Buffer.from(normalized, "base64");
  const key = createPublicKey({ key: der, format: "der", type: "spki" });
  if (key.asymmetricKeyType !== "rsa" || key.asymmetricKeyDetails?.modulusLength !== 4096) {
    throw new Error("Invalid M-Pesa RSA public key configuration.");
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

async function authorize(req: Request) {
  const auth = req.headers.get("authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return null;
  const token = auth.slice(7);
  const anon = Deno.env.get("SUPABASE_ANON_KEY");
  if (!anon) throw new Error("Missing Supabase Auth configuration.");
  const userClient = createClient(PROJECT_URL, anon, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: auth } },
  });
  const { data: { user }, error } = await userClient.auth.getUser(token);
  if (error || !user || secondFactorPending(token, user)) return null;
  const { data: member, error: memberError } = await admin
    .from("platform_members")
    .select("user_id")
    .eq("user_id", user.id)
    .eq("role", "super_admin")
    .eq("active", true)
    .maybeSingle();
  if (memberError || !member) return null;
  return user;
}

async function loadConfig() {
  const { data, error } = await admin.rpc("get_mpesa_gateway_runtime_config");
  if (error || !data) throw new Error("Manual M-Pesa configuration is unavailable.");
  const cfg = data as Record<string, unknown>;
  if (cfg.environment !== "sandbox" || cfg.sandbox_test_enabled !== true) {
    throw new Error("Sandbox test is disabled or the active environment is not Sandbox.");
  }
  const base = new URL(String(cfg.api_base_url ?? ""));
  if (base.hostname !== "api.sandbox.vm.co.mz" || base.protocol !== "https:") {
    throw new Error("M-Pesa Sandbox gateway mismatch.");
  }
  const apiKey = String(cfg.api_key ?? "");
  const publicKey = String(cfg.public_key ?? "");
  const origin = "*";
  const c2bPort = String(cfg.c2b_port ?? "");
  const statusPort = String(cfg.status_port ?? "");
  const serviceProviderCode = String(cfg.service_provider_code ?? "");
  const msisdn = String(cfg.sandbox_test_msisdn ?? "");
  const amount = String(cfg.sandbox_test_amount ?? "");
  if (!apiKey || !publicKey || !origin || !serviceProviderCode || !/^2588[45][0-9]{7}$/.test(msisdn) || !/^\d+(\.\d{1,2})?$/.test(amount) || Number(amount) <= 0) {
    throw new Error("M-Pesa credentials, shortcode or test parameters are incomplete.");
  }
  for (const port of [c2bPort,statusPort]) {
    if (!/^\d{1,5}$/.test(port) || Number(port)<1 || Number(port)>65535) throw new Error("M-Pesa port configuration is invalid.");
  }
  return {
    base, apiKey, publicKey, origin, c2bPort, statusPort, serviceProviderCode,
    c2bPath:String(cfg.c2b_path), statusPath:String(cfg.status_path),
    timeoutMs:Number(cfg.timeout_ms ?? 60000), msisdn, amount,
  };
}

async function providerRequest<T>(cfg: Awaited<ReturnType<typeof loadConfig>>, path: string, port: string, method: "GET" | "POST", payload?: Record<string, string>): Promise<T> {
  const url = new URL(cfg.base);
  url.port = port;
  url.pathname = path;
  if (method === "GET" && payload) for (const [k,v] of Object.entries(payload)) url.searchParams.set(k,v);
  const response = await fetch(url, {
    method,
    headers: {
      authorization: "Bearer " + bearerToken(cfg.apiKey, cfg.publicKey),
      "content-type": "application/json",
      accept: "application/json",
      origin: cfg.origin,
    },
    ...(method === "POST" && payload ? { body: JSON.stringify(payload) } : {}),
    signal: AbortSignal.timeout(cfg.timeoutMs),
  });
  const raw = await response.text();
  let data: Record<string, unknown>;
  try { data = raw ? JSON.parse(raw) : {}; } catch { throw new Error("M-Pesa returned a non-JSON response (HTTP " + response.status + ")."); }
  if (!response.ok && typeof data.output_ResponseCode !== "string") throw new Error("M-Pesa HTTP " + response.status + ": request rejected");
  return data as T;
}

export async function handler(req: Request): Promise<Response> {
  if (req.method !== "POST" && req.method !== "GET") return json({ error: "Method not allowed" }, 405);
  try {
    const user = await authorize(req);
    if (!user) return json({ error: "Unauthorized" }, 401);
    const cfg = await loadConfig();
    const testKey = "mpesa-sandbox-c2b-" + cfg.serviceProviderCode + "-" + cfg.msisdn + "-" + cfg.amount;
    if (req.method === "POST") {
      const { data: existing, error: readError } = await admin
        .from("mpesa_sandbox_test_runs").select("*").eq("test_key", testKey).maybeSingle();
      if (readError) throw new Error("Unable to read test ledger.");
      if (existing) return json({ result: "already_attempted", payment_request_sent_previously: true, test: existing }, 409);

      const suffix = crypto.randomUUID().replaceAll("-", "").slice(0, 12).toUpperCase();
      const thirdPartyReference = "METEST" + suffix;
      const transactionReference = "MTEST" + suffix;
      const { data: inserted, error: insertError } = await admin.from("mpesa_sandbox_test_runs").insert({
        test_key: testKey, user_id: user.id, customer_msisdn: cfg.msisdn, amount: Number(cfg.amount),
        third_party_reference: thirdPartyReference, transaction_reference: transactionReference, status: "REQUESTING",
      }).select("*").single();
      if (insertError || !inserted) return json({ error: "Test already reserved or ledger unavailable; no duplicate request sent." }, 409);

      try {
        const payload = {
          input_TransactionReference: transactionReference,
          input_CustomerMSISDN: cfg.msisdn,
          input_Amount: cfg.amount,
          input_ThirdPartyReference: thirdPartyReference,
          input_ServiceProviderCode: cfg.serviceProviderCode,
        };
        let result: Record<string, unknown> = {};
        let code = "";
        for (let attempt = 1; attempt <= 3; attempt += 1) {
          result = await providerRequest<Record<string, unknown>>(cfg, cfg.c2bPath, cfg.c2bPort, "POST", payload);
          code = String(result.output_ResponseCode ?? "").trim().toUpperCase();
          if (code !== "INS-16" || attempt === 3) break;
          await new Promise((resolve) => setTimeout(resolve, 500));
        }
        const rawTransactionId = String(result.output_TransactionID ?? "").trim();
        const transactionId = rawTransactionId && rawTransactionId.toUpperCase() !== "N/A" ? rawTransactionId : null;
        const accepted = code === "INS-0" && Boolean(transactionId);
        await admin.from("mpesa_sandbox_test_runs").update({
          status: accepted ? "ACCEPTED" : code === "INS-9" || code === "INS-10" || !code ? "UNKNOWN" : "REJECTED",
          provider_conversation_id: result.output_ConversationID ?? null,
          provider_transaction_id: transactionId,
          provider_response_code: code || null,
          provider_response_desc: result.output_ResponseDesc ?? null,
          updated_at: new Date().toISOString(),
        }).eq("id", inserted.id);
        return json({ result: accepted ? "request_accepted_by_gateway" : "gateway_response_received", test: {
          msisdn: cfg.msisdn, amount_mzn: Number(cfg.amount), third_party_reference: thirdPartyReference,
          conversation_id: result.output_ConversationID ?? null, transaction_id: transactionId, response_code: code,
          response_description: result.output_ResponseDesc ?? null, status: accepted ? "ACCEPTED" : code === "INS-9" || code === "INS-10" || !code ? "UNKNOWN" : "REJECTED",
        }});
      } catch (error) {
        await admin.from("mpesa_sandbox_test_runs").update({
          status: "UNKNOWN", provider_response_desc: error instanceof Error ? error.message.slice(0, 500) : "Unknown provider outcome",
          updated_at: new Date().toISOString(),
        }).eq("id", inserted.id);
        return json({ result: "unknown_outcome_do_not_retry", message: "The provider outcome is uncertain. Query status before any further attempt.", third_party_reference: thirdPartyReference }, 502);
      }
    }

    const { data: test, error: testError } = await admin.from("mpesa_sandbox_test_runs")
      .select("*").eq("test_key", testKey).maybeSingle();
    if (testError) throw new Error("Unable to load test record.");
    if (!test) return json({ error: "No Sandbox test request exists yet." }, 404);
    if (!test.provider_transaction_id) return json({ result: "pending_transaction_id_unavailable", message: "Ainda não existe TransactionID para consultar; não envie outro pedido.", test: { third_party_reference: test.third_party_reference, response_code: test.provider_response_code ?? null } }, 202);
    const result = await providerRequest<Record<string, unknown>>(cfg, cfg.statusPath, cfg.statusPort, "GET", {
      input_ThirdPartyReference: test.third_party_reference,
      input_QueryReference: test.provider_transaction_id,
      input_ServiceProviderCode: cfg.serviceProviderCode,
    });
    const returnedRef = String(result.output_ThirdPartyReference ?? "");
    if (returnedRef !== test.third_party_reference) return json({ error: "Provider reference mismatch; status not applied." }, 409);
    return json({ result: "status_retrieved", test: {
      msisdn: test.customer_msisdn, amount_mzn: Number(test.amount),
      third_party_reference: test.third_party_reference,
      conversation_id: result.output_ConversationID ?? test.provider_conversation_id,
      transaction_id: test.provider_transaction_id,
      response_code: result.output_ResponseCode ?? null,
      response_description: result.output_ResponseDesc ?? null,
      transaction_status: result.output_ResponseTransactionStatus ?? "N/A",
    }});
  } catch (error) {
    const message = error instanceof Error ? error.message : "Unexpected server error.";
    return json({ error: message }, 503);
  }
}

if (Deno.env.get("MOZEMPRESAS_EDGE_HANDLER_TEST") !== "1") {
  Deno.serve(handler);
}

