import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const read = (path: string) => readFileSync(path, "utf8");

describe("B8 transversal advertising admin boundary", () => {
  const helper = read("lib/admin/super-admin-read.ts");
  const platformHelper = read("lib/admin/platform-admin-read.ts");
  const advertisingPage = read("app/dashboard/admin/publicidade/page.tsx");
  const monetizationPage = read("app/dashboard/admin/monetizacao/page.tsx");
  const controlPage = read("app/dashboard/admin/page.tsx");
  const partnerManagementPage = read("app/dashboard/admin/parceiros/gestao/page.tsx");
  const privilegedPages = [advertisingPage, monetizationPage, controlPage];
  const migration = read("supabase/migrations/20261217100000_b8_transversal_advertising_reconciliation.sql");

  it("keeps the Super Admin privileged client behind its authorization guard", () => {
    expect(helper).toMatch(/^import "server-only";/);
    expect(helper.indexOf("if (!authorized)")).toBeGreaterThan(-1);
    expect(helper.indexOf("if (!authorized)")).toBeLessThan(helper.indexOf("return createServiceRoleClient()"));
  });

  it("keeps the internal platform client behind its DB-backed permission guard", () => {
    expect(platformHelper).toMatch(/^import "server-only";/);
    expect(platformHelper.indexOf("await requirePlatformPermission(permission")).toBeGreaterThan(-1);
    expect(platformHelper.indexOf("await requirePlatformPermission(permission")).toBeLessThan(platformHelper.indexOf("return createServiceRoleClient()"));
    expect(partnerManagementPage).toContain('createPlatformAdminReadClient(canManagePartners ? "partners.manage" : "partners.view")');
    expect(partnerManagementPage).toContain('hasCurrentPlatformPermission("partners.exclusivity.approve")');
    expect(partnerManagementPage).not.toContain("getSuperAdminContext");
  });

  it("routes restricted advertising tables through the guarded server client", () => {
    for (const table of [
      "partner_ad_campaigns",
      "advertising_requests",
      "ad_delivery_events",
      "partner_ad_campaign_status_events",
      "advertising_admin_events",
    ]) {
      expect(advertisingPage).toContain(`adminRead.from("${table}")`);
      expect(advertisingPage).not.toContain(`supabase.from("${table}")`);
    }
    expect(advertisingPage).not.toContain('adminRead.from("partner_ad_products")');
    expect(advertisingPage).not.toContain("credit_price");
    expect(advertisingPage).not.toContain("issuePartnerAdPayment");
    expect(monetizationPage).toContain('adminRead.from("partner_ad_products")');
    expect(monetizationPage).toContain('adminRead.from("ad_delivery_events")');
    expect(monetizationPage).not.toContain('supabase.from("partner_ad_products")');
    expect(monetizationPage).not.toContain('supabase.from("ad_delivery_events")');
    expect(controlPage).toContain('adminRead.from("partner_ad_campaigns")');
    expect(controlPage).not.toContain('supabase.from("partner_ad_campaigns")');
    for (const table of ["partner_ad_products", "partner_ad_campaigns", "partner_ad_campaign_status_events"]) {
      expect(partnerManagementPage).toContain(`adminRead.from("${table}")`);
      expect(partnerManagementPage).not.toContain(`supabase.from("${table}")`);
    }
  });

  it("preserves settlement evidence immutability and F4.05 deadline semantics", () => {
    expect(migration).toContain("add column if not exists payment_reference text");
    expect(migration).toContain("add column if not exists paid_at timestamptz");
    expect(migration).toContain("BUSINESS_PROMOTION_SETTLEMENT_EVIDENCE_IMMUTABLE");
    expect(migration).toContain("guard_business_promotion_settlement_evidence");
    expect(migration).toContain("ADVERTISING_SETTLEMENT_EVIDENCE_IMMUTABLE");
    expect(migration).toContain("bank_transfer_expires_at<=now()");
    expect(migration).toContain("now()+interval '24 hours'");
    expect(migration).toContain("when 'AWAITING_PAYMENT' then p_new_status in ('AWAITING_PAYMENT','PAID','REJECTED','CANCELLED')");
    expect(migration).toContain("BANK_TRANSFER_CONFIRMATION_EXPIRED");
    expect(migration).toContain("admin_advertising_delivery_metrics_f377");
    expect(migration).toContain("admin_transition_partner_ad_campaign");
  });

  it("authorises Super Admin sessions before constructing privileged read clients", () => {
    for (const page of privilegedPages) {
      const auth = page.indexOf("getSuperAdminContext");
      const guardMatch = page.match(/if\s*\(\s*!authorized(?:\s*\|\|\s*!user)?\s*\)/);
      const guard = guardMatch?.index ?? -1;
      const client = page.indexOf("createSuperAdminReadClient(authorized)");
      expect(auth).toBeGreaterThanOrEqual(0);
      expect(guard).toBeGreaterThan(auth);
      expect(client).toBeGreaterThan(guard);
    }
  });

  it("does not reopen direct client reads on protected advertising telemetry", () => {
    expect(migration).not.toMatch(/grant\s+select\s+on\s+(?:table\s+)?public\.ad_delivery_events\s+to\s+(?:anon|authenticated)/i);
    expect(migration).not.toMatch(/grant\s+select\s+on\s+(?:table\s+)?public\.advertising_requests\s+to\s+(?:anon|authenticated)/i);
  });
});
