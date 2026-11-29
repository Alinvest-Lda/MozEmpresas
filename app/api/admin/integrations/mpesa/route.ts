import { NextResponse } from "next/server";
import { getSuperAdminContext } from "@/lib/auth/super-admin";

export const dynamic = "force-dynamic";

export async function GET() {
  const { supabase, authorized } = await getSuperAdminContext();
  if (!authorized) return NextResponse.json({ error: "SUPER_ADMIN_REQUIRED" }, { status: 403 });
  const { data, error } = await supabase.rpc("admin_get_mpesa_gateway_config");
  if (error) return NextResponse.json({ error: "MPESA_CONFIGURATION_UNAVAILABLE" }, { status: 503 });
  return NextResponse.json({ config: data }, { headers: { "Cache-Control": "no-store" } });
}

export async function PUT(request: Request) {
  const { supabase, authorized } = await getSuperAdminContext();
  if (!authorized) return NextResponse.json({ error: "SUPER_ADMIN_REQUIRED" }, { status: 403 });
  let body: unknown;
  try { body = await request.json(); } catch { return NextResponse.json({ error: "INVALID_JSON" }, { status: 400 }); }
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
  });
  if (error) {
    const known = ["MPESA_CREDENTIALS_REQUIRED","INVALID_MPESA_ENVIRONMENT","INVALID_MPESA_BASE_URL","PRODUCTION_REQUIRES_HTTPS","SANDBOX_HOST_MISMATCH","INVALID_SHORTCODE","INVALID_API_PATH","INVALID_ORIGIN","INVALID_API_PORT","INVALID_TIMEOUT","RESPONSE_URL_REQUIRES_HTTPS","INVALID_TEST_MSISDN","INVALID_MPESA_API_KEY_LENGTH","INVALID_MPESA_PUBLIC_KEY"];
    const code = known.find((item) => error.message.includes(item));
    return NextResponse.json({ error: code ?? "MPESA_CONFIGURATION_SAVE_FAILED" }, { status: 400 });
  }
  return NextResponse.json({ config: data }, { headers: { "Cache-Control": "no-store" } });
}
