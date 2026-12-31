import { NextResponse } from "next/server";
import { getSuperAdminContext } from "@/lib/auth/super-admin";
import { enforceRateLimit, rateLimitResponse } from "@/lib/security/rate-limit";

export const dynamic = "force-dynamic";

const MAX_CONFIGURATION_BODY_BYTES = 16 * 1024;

export async function GET(request: Request) {
  const { supabase, authorized } = await getSuperAdminContext();
  if (!authorized) return NextResponse.json({ error: "SUPER_ADMIN_REQUIRED" }, { status: 403 });

  const rate = await enforceRateLimit(request, {
    limit: 60,
    windowSeconds: 60,
    scope: "admin-mpesa-config-read",
  });
  if (!rate.allowed) return rateLimitResponse(rate.unavailable);

  const [{ data, error }, { data: audit, error: auditError }] = await Promise.all([
    supabase.rpc("admin_get_mpesa_gateway_config"),
    supabase.rpc("admin_list_mpesa_gateway_config_changes", { p_limit: 30 }),
  ]);
  if (error || auditError) return NextResponse.json({ error: "MPESA_CONFIGURATION_UNAVAILABLE" }, { status: 503 });
  return NextResponse.json({ config: data, audit: audit ?? [] }, { headers: { "Cache-Control": "no-store" } });
}

export async function PUT(request: Request) {
  const { supabase, authorized } = await getSuperAdminContext();
  if (!authorized) return NextResponse.json({ error: "SUPER_ADMIN_REQUIRED" }, { status: 403 });

  const declaredLength = Number(request.headers.get("content-length") ?? 0);
  if (Number.isFinite(declaredLength) && declaredLength > MAX_CONFIGURATION_BODY_BYTES) {
    return NextResponse.json({ error: "PAYLOAD_TOO_LARGE" }, { status: 413, headers: { "Cache-Control": "no-store" } });
  }

  const rate = await enforceRateLimit(request, {
    limit: 20,
    windowSeconds: 60,
    scope: "admin-mpesa-config-write",
  });
  if (!rate.allowed) return rateLimitResponse(rate.unavailable);

  let rawBody: string;
  try {
    rawBody = await request.text();
  } catch {
    return NextResponse.json({ error: "INVALID_JSON" }, { status: 400 });
  }
  if (new TextEncoder().encode(rawBody).byteLength > MAX_CONFIGURATION_BODY_BYTES) {
    return NextResponse.json({ error: "PAYLOAD_TOO_LARGE" }, { status: 413, headers: { "Cache-Control": "no-store" } });
  }

  let body: unknown;
  try {
    body = JSON.parse(rawBody);
  } catch {
    return NextResponse.json({ error: "INVALID_JSON" }, { status: 400 });
  }
  if (!body || typeof body !== "object" || Array.isArray(body)) return NextResponse.json({ error: "INVALID_PAYLOAD" }, { status: 400 });
  const input = body as Record<string, unknown>;
  const config = input.config;
  if (!config || typeof config !== "object" || Array.isArray(config)) return NextResponse.json({ error: "INVALID_CONFIGURATION" }, { status: 400 });
  const apiKey = typeof input.api_key === "string" ? input.api_key : null;
  const publicKey = typeof input.public_key === "string" ? input.public_key : null;
  const { data, error } = await supabase.rpc("admin_save_mpesa_gateway_config", {
    p_config: config,
    p_api_key: apiKey,
    p_public_key: publicKey,
    p_reason: typeof input.reason === "string" ? input.reason : null,
  });
  if (error) {
    const known = ["MPESA_ENVIRONMENT_CREDENTIALS_REQUIRED","PRODUCTION_HOST_MISMATCH","MPESA_CREDENTIALS_REQUIRED","INVALID_MPESA_ENVIRONMENT","INVALID_MPESA_BASE_URL","PRODUCTION_REQUIRES_HTTPS","SANDBOX_HOST_MISMATCH","INVALID_SHORTCODE","INVALID_API_PATH","INVALID_ORIGIN","INVALID_API_PORT","INVALID_TIMEOUT","RESPONSE_URL_REQUIRES_HTTPS","INVALID_TEST_MSISDN","SANDBOX_TEST_MSISDN_REQUIRED","INVALID_TEST_AMOUNT","INVALID_MPESA_API_KEY_LENGTH","INVALID_MPESA_PUBLIC_KEY","INVALID_MPESA_CONFIGURATION_REASON"];
    const code = known.find((item) => error.message.includes(item));
    return NextResponse.json({ error: code ?? "MPESA_CONFIGURATION_SAVE_FAILED" }, { status: 400, headers: { "Cache-Control": "no-store" } });
  }
  return NextResponse.json({ config: data }, { headers: { "Cache-Control": "no-store" } });
}
