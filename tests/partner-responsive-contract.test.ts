import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const css = readFileSync("app/parceiro/partner.css", "utf8");
const page = readFileSync("app/parceiro/publicidade/page.tsx", "utf8");
const proof = readFileSync("components/partner-bank-transfer-proof.tsx", "utf8");

describe("B6.4 partner workspace responsive and payment-state contracts", () => {
  it("defines tablet and mobile layout transitions for the partner workspace", () => {
    expect(css).toContain("@media(max-width:1100px)");
    expect(css).toContain("@media(max-width:850px)");
    expect(css).toContain("@media(max-width:600px)");
    expect(css).toContain(".partner-sidebar{display:none}");
    expect(css).toContain(".partner-main{margin-left:0}");
    expect(css).toContain(".partner-metrics-grid,.partner-home-metrics,.partner-product-grid");
    expect(css).toContain(".partner-content{width:calc(100% - 24px)");
  });

  it("keeps proof upload controls touch-sized and feedback accessible", () => {
    expect(css).toContain(".partner-proof-form button{min-height:44px");
    expect(proof).toContain('aria-busy={busy}');
    expect(proof).toContain('role="alert" aria-live="assertive"');
    expect(proof).toContain('role="status" aria-live="polite"');
  });

  it("uses the explicit payment-state helper in the partner campaign view", () => {
    expect(page).toContain("partnerPaymentStatus");
    expect(page).toContain("paymentState.label");
    expect(page).toContain('timeZone:"Africa/Maputo"');
  });
});
