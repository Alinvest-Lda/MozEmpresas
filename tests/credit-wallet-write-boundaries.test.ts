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
});
