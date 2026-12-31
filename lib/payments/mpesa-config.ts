import "server-only";

import { createServiceRoleClient } from "@/lib/supabase/service-role";
import { mpesaAvailability, type MpesaAvailability, type MpesaGatewayState } from "@/lib/payments/mpesa-availability";
import type { MpesaConfig } from "@/lib/payments/mpesa-client";

export type MpesaRuntimeConfig = MpesaConfig & MpesaGatewayState;

export async function loadMpesaConfig(privileged: ReturnType<typeof createServiceRoleClient>): Promise<MpesaRuntimeConfig> {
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
    testEnabled: value.sandbox_test_enabled === true,
    testMsisdn: typeof value.sandbox_test_msisdn === "string" ? value.sandbox_test_msisdn : "",
  };
}

/** Whether each purchase flow can offer M-Pesa now. Carries no configuration value. */
export async function getMpesaAvailability(): Promise<MpesaAvailability> {
  try {
    return mpesaAvailability(await loadMpesaConfig(createServiceRoleClient()));
  } catch {
    return mpesaAvailability(null);
  }
}
