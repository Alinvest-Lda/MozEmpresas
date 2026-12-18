import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const read = (path: string) => readFileSync(path, "utf8");

describe("B8 transversal advertising admin boundary", () => {
  const helper = read("lib/admin/super-admin-read.ts");
  const advertisingPage = read("app/dashboard/admin/publicidade/page.tsx");
  const controlPage = read("app/dashboard/admin/page.tsx");
  const monetizationPage = read("app/dashboard/admin/monetizacao/page.tsx");
  const migration = read("supabase/migrations/20261217100000_b8_transversal_advertising_reconciliation.sql");

  it("keeps the privileged client server-only and behind the Super Admin guard", () => {
    expect(helper).toMatch(/^import "server-only";/);
    expect(helper.indexOf("if (!authorized)")).toBeGreaterThan(-1);
    expect(helper.indexOf("if (!authorized)")).toBeLessThan(helper.indexOf("return createServiceRoleClient()"));
  });

  it("routes restricted advertising tables through the guarded server client", () => {
    for (const table of [
      "partner_ad_campaigns",
      "advertising_requests",
      "ad_delivery_events",
      "partner_ad_products",
      "partner_ad_campaign_status_events",
      "advertising_admin_events",
    ]) {
      expect(advertisingPage).toContain(`adminRead.from("${table}")`);
      expect(advertisingPage).not.toContain(`supabase.from("${table}")`);
    }
    expect(monetizationPage).toContain('adminRead.from("partner_ad_products")');
    expect(monetizationPage).toContain('adminRead.from("ad_delivery_events")');
    expect(monetizationPage).not.toContain('supabase.from("partner_ad_products")');
    expect(monetizationPage).not.toContain('supabase.from("ad_delivery_events")');
    expect(controlPage).toContain('adminRead.from("partner_ad_campaigns")');
    expect(controlPage).not.toContain('supabase.from("partner_ad_campaigns")');
  });

  it("preserves settlement evidence immutability and F4.05 deadline semantics", () => {
    expect(migration).toContain("ADVERTISING_SETTLEMENT_EVIDENCE_IMMUTABLE");
    expect(migration).toContain("bank_transfer_expires_at<=now()");
    expect(migration).toContain("now()+interval '24 hours'");
    expect(migration).toContain("when 'AWAITING_PAYMENT' then p_new_status in ('AWAITING_PAYMENT','PAID','REJECTED','CANCELLED')");
    expect(migration).toContain("BANK_TRANSFER_CONFIRMATION_EXPIRED");
    expect(migration).toContain("admin_advertising_delivery_metrics_f377");
    expect(migration).toContain("admin_transition_partner_ad_campaign");
  });

  it("does not turn incomplete financial audit metrics into zero values", () => {
    expect(monetizationPage).toContain("const formatMetric = (value: unknown)");
    expect(monetizationPage).toContain("!f327Complete");
    expect(monetizationPage).toContain("!audit328Complete");
    expect(monetizationPage).toContain("!queue329Complete");
    expect(monetizationPage).not.toContain("audit328.total_issues ?? 0");
    expect(monetizationPage).not.toContain("audit328.error_count ?? 0");
    expect(monetizationPage).not.toContain("audit328.warning_count ?? 0");
    expect(monetizationPage).not.toContain("Number(x.credits ?? 0)");
    expect(monetizationPage).not.toContain("Number(x.credits_charged ?? 0)");
  });
  it("renders only safe HTTP(S) URLs for public advertising creatives", () => {
    const publicAd = read("components/public-ad.tsx");
    expect(publicAd).toContain('import { safeHref } from "@/lib/security/safe-href"');
    expect(publicAd).toContain("const safeImageUrl=safeHref(ad.image_url)");
    expect(publicAd).toContain("const safeTargetUrl=safeHref(ad.target_url)");
    expect(publicAd).not.toContain("src={ad.image_url}");
    expect(publicAd).not.toContain("href={ad.target_url}");
    expect(publicAd).toContain("failedImageUrl!==safeImageUrl");
    expect(publicAd).toContain("onError={imageFallback}");
    expect(publicAd).toContain("public-ad-billboard-image-fallback");
    expect(publicAd).toContain("<span>PUBLICIDADE</span>");
  });

  it("routes every public advertising surface through the canonical decision component", () => {
    const publicPages = [
      ["app/page.tsx", "HOME"],
      ["app/empresas/page.tsx", "DIRECTORY"],
      ["app/marketplace/page.tsx", "MARKETPLACE"],
      ["app/oportunidades/page.tsx", "OPPORTUNITIES"],
    ] as const;
    for (const [path, surface] of publicPages) {
      const page = read(path);
      expect(page).toContain("PublicAd");
      expect(page).toContain("@/components/public-ad");
      expect(page).toContain(`surface="${surface}"`);
    }
    const publicAd = read("components/public-ad.tsx");
    const decisionClient = read("lib/advertising/client-decision.ts");
    expect(publicAd).toContain("requestAdDecision<Ad>");
    expect(decisionClient).toContain('fetch("/api/ads/decision"');
    expect(publicAd).toContain('eventType:"CLICK"');
  });

  it("announces partner campaign form errors and success to assistive technology", () => {
    const partnerActions = read("components/partner-actions.tsx");
    expect(partnerActions).toContain('role="alert" aria-live="assertive"');
    expect(partnerActions).toContain('role="status" aria-live="polite"');
    expect(partnerActions).toContain('aria-label="Pedido de campanha publicitária"');
    expect(partnerActions).toContain("aria-busy={p}");
  });

  it("keeps partner campaign form controls readable and touch-accessible", () => {
    const partnerStyles = read("app/parceiro/partner.css");
    expect(partnerStyles).toContain(".partner-form-card input,.partner-form-card select,.partner-form-card textarea{font-size:14px");
    expect(partnerStyles).toContain("min-height:44px");
    expect(partnerStyles).toContain(".partner-form-error,.partner-form-ok{font-size:12px");
  });

  it("keeps the partner mobile navigation keyboard-accessible", () => {
    const mobileMenu = read("components/partner-mobile-menu.tsx");
    expect(mobileMenu).toContain('aria-expanded={open}');
    expect(mobileMenu).toContain('aria-controls="partner-mobile-menu"');
    expect(mobileMenu).toContain('event.key==="Escape"');
    expect(mobileMenu).toContain('event.key!=="Tab"');
    expect(mobileMenu).toContain("triggerRef.current?.focus()");
    expect(mobileMenu).toContain("panelRef.current");
  });

  it("does not reopen direct client reads on protected advertising telemetry", () => {
    expect(migration).not.toMatch(/grant\s+select\s+on\s+(?:table\s+)?public\.ad_delivery_events\s+to\s+(?:anon|authenticated)/i);
    expect(migration).not.toMatch(/grant\s+select\s+on\s+(?:table\s+)?public\.advertising_requests\s+to\s+(?:anon|authenticated)/i);
  });
});
