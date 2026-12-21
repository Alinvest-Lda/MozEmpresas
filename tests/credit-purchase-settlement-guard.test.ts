import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

describe("B6.11 credit purchase payment-method settlement guard", () => {
  const migration = readFileSync(
    "supabase/migrations/20261221200000_b6_credit_purchase_payment_method_guard.sql",
    "utf8",
  );

  it("allows the M-Pesa settlement RPC to credit only M-Pesa purchase requests", () => {
    expect(migration).toContain("confirm_mpesa_credit_purchase(text,text,numeric,text,jsonb)");
    expect(migration).toContain("v_request.payment_method is distinct from 'MPESA'");
    expect(migration).toContain("CREDIT_PURCHASE_PAYMENT_METHOD_MISMATCH");
    expect(migration).toContain("B6.11_CREDIT_PURCHASE_PAYMENT_METHOD_ANCHOR_MISMATCH");
  });

  it("preserves service-role-only execution of the settlement RPC", () => {
    expect(migration).toContain("from public, anon, authenticated");
    expect(migration).toContain("to service_role");
  });

  it("uses the locked request already loaded by the atomic settlement function", () => {
    expect(migration).toContain("pg_get_functiondef");
    expect(migration).toContain("replace(v_definition,v_old,v_new)");
    expect(migration).not.toContain("update public.credit_purchase_requests");
  });
});
