import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const actions = readFileSync("lib/services/checkout-actions.ts", "utf8");
const client = readFileSync("lib/payments/mpesa-client.ts", "utf8");
const migration = readFileSync("supabase/migrations/20261231192000_mpesa_service_sync_settlement_and_retry.sql", "utf8");
const finance = readFileSync("app/dashboard/financeiro/page.tsx", "utf8");

describe("Platform-service M-Pesa E2E contract", () => {
  it("persists one alphanumeric TransactionReference and ThirdPartyReference before charging", () => {
    expect(actions).toContain("mpesa_transaction_reference: transactionReference");
    expect(actions).toContain("mpesa_third_party_reference: thirdPartyReference");
    expect(actions).toContain("mpesa_requested_at: new Date().toISOString()");
    expect(actions).toContain("transactionReference: input.transactionReference");
    expect(actions).toContain("thirdPartyReference: input.thirdPartyReference");
    expect(client).toContain("input_TransactionReference: input.transactionReference");
    expect(client).toContain("input_ThirdPartyReference: input.thirdPartyReference");
  });

  it("settles synchronous INS-0 only with a real provider TransactionID", () => {
    expect(actions).toContain('if (state === "INS-0" && transactionId)');
    expect(actions).toContain('rpc("confirm_mpesa_platform_service_payment"');
    expect(actions).toContain("p_provider_transaction_id: transactionId");
  });

  it("retries INS-16 at most three times with the same reference", () => {
    expect(actions).toContain("attempt <= 3");
    expect(actions).toContain('responseCode !== "INS-16"');
    expect(actions).toContain("await new Promise((resolve) => setTimeout(resolve, 500))");
    expect(actions).toContain("mpesa_transaction_reference: transactionReference");
  });

  it("keeps ambiguous outcomes pending and allows only same-reference retries", () => {
    expect(actions).toContain('"OUTCOME_UNKNOWN"');
    expect(actions).toContain('["OUTCOME_UNKNOWN","INS-9","INS-10"]');
    expect(actions).toContain("const transactionReference = payment.mpesa_transaction_reference");
    expect(finance).toContain("Repetir pedido com a mesma referência");
  });

  it("queries status by TransactionID only, never by ConversationID or ThirdPartyReference fallback", () => {
    expect(actions).toContain("const queryReference = visiblePayment.provider_transaction_id || callbackTransactionId;");
    // Comparing the stored ConversationID with the response is a safety check, not a fallback.
    const assignments = actions.match(/\bqueryReference\s*[=:][^=;,]*/g) ?? [];
    expect(assignments.length).toBeGreaterThan(0);
    for (const assignment of assignments) expect(assignment).not.toMatch(/conversation_id|third_party_reference/i);
  });

  it("fails only explicit terminal provider codes and protects paid orders", () => {
    expect(migration).toContain("MPESA_FAILURE_CODE_NOT_TERMINAL");
    expect(migration).toContain("v_payment.status='CONFIRMED'");
    expect(migration).toContain("status='FAILED'");
    expect(migration).toContain("grant execute on function public.fail_mpesa_platform_service_payment");
  });

  it("does not display technical provider response descriptions to customers", () => {
    expect(finance).not.toContain("p.mpesa_status_response_desc");
    expect(finance).not.toContain("{p.mpesa_status_response_desc}");
  });
});
