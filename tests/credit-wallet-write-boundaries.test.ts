import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const walletMigration = readFileSync(
  "supabase/migrations/20261221190000_b6_wallet_balance_rpc_only.sql",
  "utf8",
);
const ledgerMigration = readFileSync(
  "supabase/migrations/20261221180000_b6_credit_ledger_append_only.sql",
  "utf8",
);
const adjustmentMigration = readFileSync(
  "supabase/migrations/20261119173000_credit_wallet_audited_adjustments.sql",
  "utf8",
);
const adminActions = readFileSync("lib/credit-purchases/admin-actions.ts", "utf8");
const adminPage = readFileSync("app/dashboard/admin/monetizacao/creditos/page.tsx", "utf8");
const businessPage = readFileSync("app/dashboard/monetizacao/creditos/page.tsx", "utf8");


const financialRpcMigrations = [
  readFileSync("supabase/migrations/20261119150000_atomic_admin_credit_purchase_decisions.sql", "utf8"),
  readFileSync("supabase/migrations/20261119160000_mpesa_credit_payment_reconciliation.sql", "utf8"),
  readFileSync("supabase/migrations/20261119180000_credit_financial_reconciliation_and_reporting.sql", "utf8"),
  readFileSync("supabase/migrations/20261119200000_f37_idempotent_platform_service_credit_checkout.sql", "utf8"),
  readFileSync("supabase/migrations/20261119230000_f310_service_order_cancellation_and_compensating_refunds.sql", "utf8"),
  readFileSync("supabase/migrations/20261122124000_f325e_partner_campaign_cancellation_and_compensating_refunds.sql", "utf8"),
  readFileSync("supabase/migrations/20261127133000_f382_business_ad_campaign_refund_evidence.sql", "utf8"),
  readFileSync("supabase/migrations/20261127134000_f383_partner_ad_expired_unactivated_refunds.sql", "utf8"),
  readFileSync("supabase/migrations/20261221100000_guard_credit_purchase_manual_settlement.sql", "utf8"),
  readFileSync("supabase/migrations/20261221170000_b6_credit_refund_source_reconciliation.sql", "utf8"),
  readFileSync("supabase/migrations/20261221210000_b6_mpesa_credit_purchase_end_to_end.sql", "utf8"),
];

describe("B6 wallet and credit-ledger write boundaries", () => {
  it("revokes direct service-role writes to wallet balances", () => {
    expect(walletMigration).toContain(
      "revoke insert, update, delete, truncate on table public.business_credit_wallets from service_role",
    );
  });

  it("keeps the transaction ledger append-only without blocking new entries", () => {
    expect(ledgerMigration).toContain(
      "before update or delete on public.credit_transactions",
    );
    expect(ledgerMigration).toContain(
      "revoke update, delete, truncate on table public.credit_transactions from service_role",
    );
    expect(ledgerMigration).not.toMatch(/revoke\s+insert\s+on\s+table\s+public\.credit_transactions/i);
  });

  it("preserves audited wallet adjustments through the SECURITY DEFINER RPC", () => {
    expect(adjustmentMigration).toMatch(
      /create or replace function public\.admin_adjust_credit_wallet[\s\S]*?security definer/i,
    );
    expect(adjustmentMigration).toContain("insert into public.credit_transactions");
    expect(adjustmentMigration).toContain("update public.business_credit_wallets");
    expect(adminActions).toContain('supabase.rpc("admin_adjust_credit_wallet"');
    expect(adminActions).not.toMatch(
      /\.from\(["'](?:business_credit_wallets|credit_transactions)["']\)\s*\.(?:insert|update|upsert|delete)/,
    );
  });

  it("limits the inspected dashboard table access to SELECT queries", () => {
    for (const source of [adminPage, businessPage]) {
      expect(source).toMatch(/\.from\(["']business_credit_wallets["']\)[\s\S]{0,160}\.select\(/);
      expect(source).toMatch(/\.from\(["']credit_transactions["']\)[\s\S]{0,160}\.select\(/);
      expect(source).not.toMatch(
        /\.from\(["'](?:business_credit_wallets|credit_transactions)["']\)\s*\.(?:insert|update|upsert|delete)/,
      );
    }
  });

  it("keeps wallet-mutating financial RPCs behind SECURITY DEFINER routines", () => {
    const requiredFunctions = [
      "admin_decide_credit_purchase",
      "confirm_mpesa_credit_purchase",
      "purchase_platform_service_with_credits",
      "admin_cancel_platform_service_order",
      "admin_cancel_partner_ad_campaign",
      "admin_cancel_business_promotion",
      "admin_adjust_credit_wallet",
    ];
    const sql = financialRpcMigrations.join("\\n");
    for (const functionName of requiredFunctions) {
      const escaped = functionName.replace(/[.*+?^${}()|[\\]\\\\]/g, "\\\\
});
");
      const definition = new RegExp(
        `create (?:or replace )?function public\\.${escaped}\\b[\\s\\S]{0,900}?security definer`,
        "i",
      );
      expect(sql, `Expected ${functionName} to retain SECURITY DEFINER privileges`).toMatch(definition);
    }
  });

  it("keeps the C2B settlement RPC service-role-only", () => {
    const c2b = financialRpcMigrations[10];
    expect(c2b).toContain("grant execute on function public.reconcile_mpesa_credit_purchase");
    expect(c2b).toContain("to service_role");
    expect(c2b).toContain("revoke all on function public.reconcile_mpesa_credit_purchase");
  });

});
