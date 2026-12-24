import { existsSync, readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const access = readFileSync("lib/auth/access.ts", "utf8");
const partnerBackoffice = readFileSync("app/dashboard/admin/parceiros/gestao/page.tsx", "utf8");
const publicPartnerPage = readFileSync("app/parceiros/page.tsx", "utf8");
const partnerAdminPage = readFileSync("app/dashboard/admin/parceiros/gestao/page.tsx", "utf8");
const partnerAdminRoute = readFileSync("app/dashboard/admin/parceiros/page.tsx", "utf8");
const partnerAdminActions = readFileSync("lib/admin/partner-institutional-actions.ts", "utf8");
const desktopAdminNav = readFileSync("components/dashboard-sidebar-nav.tsx", "utf8");
const mobileAdminNav = readFileSync("components/dashboard-mobile-menu.tsx", "utf8");
const legacyAdminRoute = readFileSync("app/admin/parceiros/page.tsx", "utf8");
const adminRoute = readFileSync("app/dashboard/admin/parceiros/page.tsx", "utf8");

describe("retired external Partner SaaS portal", () => {
  it("fails closed for partner accounts and redirects them away from the retired portal", () => {
    expect(access).toContain('if (context.accountType === "parceiro") redirect("/?partner_portal=retired")');
    expect(access).toContain('redirect("/?partner_portal=retired")');
  });

  it("keeps institutional partner management inside the MozEmpresas backoffice", () => {
    expect(partnerBackoffice).toContain('createPlatformAdminReadClient(canManagePartners ? "partners.manage" : "partners.view")');
    expect(partnerBackoffice).toContain("Não é necessário criar uma conta de utilizador para a entidade parceira.");
    expect(partnerBackoffice).toContain('from("partner_accounts")');
  });

  it("keeps the public partner page informational and routes institutions to the internal team", () => {
    expect(publicPartnerPage).toContain("Não existe portal autónomo de parceiro.");
    expect(publicPartnerPage).toContain("Propor oportunidades");
    expect(publicPartnerPage).not.toContain('href="/parceiro/');
    expect(publicPartnerPage).not.toContain("href='/parceiro/");
    expect(publicPartnerPage).not.toContain('href="/login');
    expect(publicPartnerPage).not.toContain("href='/login");
  });

  it("keeps legacy administration URLs inside the permission-guarded backoffice", () => {
    expect(legacyAdminRoute).toContain('redirect("/dashboard/admin/parceiros")');
    expect(adminRoute).toContain('requirePlatformPermission("partners.view"');
    expect(adminRoute).toContain('redirect("/dashboard/admin/parceiros/gestao")');
  });

  it("supports partner read access separately from partner mutation and commercial finance", () => {
    expect(partnerAdminRoute).toContain('requirePlatformPermission("partners.view"');
    expect(partnerAdminPage).toContain('createPlatformAdminReadClient(canManagePartners ? "partners.manage" : "partners.view")');
    expect(partnerAdminPage).toContain("hidden={!canManagePartners}");
    expect(partnerAdminPage).toContain("{canManageCommercial?<article");
    expect(partnerAdminPage).toContain("canApproveContracts");
    expect(partnerAdminActions).toContain('adminContext("partners.view")');
    expect(desktopAdminNav).toContain("canViewPartners");
    expect(mobileAdminNav).toContain("canViewPartners");
  });

  it("removes external workspace components and partner-only authorization helpers", () => {
    for (const path of [
      "app/parceiro",
      "components/partner-workspace.tsx",
      "components/partner-sidebar.tsx",
      "lib/auth/partner-permissions.ts",
      "lib/auth/partner-access.ts",
    ]) {
      expect(existsSync(path), path).toBe(false);
    }
  });
});
