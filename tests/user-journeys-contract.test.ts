import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { afterEach, describe, expect, it, vi } from "vitest";
import { buildCataloguePayload, normalizePrice } from "../lib/admin/catalogue";
import { PLATFORM_PERMISSION_KEYS, PLATFORM_ROLE_PERMISSIONS } from "../lib/auth/platform-permissions";
import { escapeHtml, isEmailConfigured, sendTransactionalEmail } from "../lib/email/resend";
import { allOpportunityTypeLabels, canSaveOpportunityType, isPublishableOpportunityType, opportunityTypes } from "../lib/opportunities/types";

const read = (path: string) => readFileSync(path, "utf8");
const files = (dir: string): string[] => readdirSync(dir).flatMap((name) => {
  const path = join(dir, name);
  return statSync(path).isDirectory() ? files(path) : [path];
});
const form = (values: Record<string, string>) => {
  const data = new FormData();
  for (const [name, value] of Object.entries(values)) data.set(name, value);
  return data;
};

describe("backoffice access by role", () => {
  it("lets every operational role into the shell and nobody else", () => {
    for (const role of ["super_admin", "system_admin", "operations_manager", "content_manager", "commercial_manager", "partnerships_manager", "intelligence_analyst", "auditor"]) {
      expect(PLATFORM_ROLE_PERMISSIONS[role]).toContain("platform.dashboard.view");
    }
    for (const role of ["admin", "operator", "support"]) expect(PLATFORM_ROLE_PERMISSIONS[role]).toEqual([]);
  });

  it("gives support to operations and system administration only", () => {
    const holders = Object.keys(PLATFORM_ROLE_PERMISSIONS).filter((role) => PLATFORM_ROLE_PERMISSIONS[role].includes("support.manage"));
    expect(holders.sort()).toEqual(["operations_manager", "super_admin", "system_admin"]);
  });

  it("guards every backoffice page on its own, not only through the layout", () => {
    const guard = /requireSuperAdmin|getSuperAdminContext|requirePlatformPermission|getPlatformPermissionContext|createPlatformAdminReadClient/;
    const unguarded = files("app/dashboard/admin").filter((path) => path.endsWith("page.tsx"))
      .filter((path) => !guard.test(read(path)) && !guard.test((() => { try { return read(path.replace(/page\.tsx$/, "layout.tsx")); } catch { return ""; } })()));
    expect(unguarded).toEqual([]);
  });

  it("uses only known permissions in the backoffice navigation", () => {
    const used = [...read("components/admin/admin-shell.tsx").matchAll(/permission:"([^"]+)"/g)].map((match) => match[1]);
    expect(used.length).toBeGreaterThan(8);
    for (const permission of used) expect(PLATFORM_PERMISSION_KEYS).toContain(permission);
  });
});

describe("opportunity types", () => {
  it("never offers the retired types", () => {
    for (const type of ["TENDER", "CONTEST", "CALL", "EVENT", "BUSINESS", "OTHER", "toString", ""]) expect(isPublishableOpportunityType(type)).toBe(false);
    expect(opportunityTypes).toHaveLength(10);
  });

  it("keeps existing records readable and editable without spreading retired types", () => {
    expect(allOpportunityTypeLabels.TENDER).toBeTruthy();
    expect(canSaveOpportunityType("TENDER", "TENDER")).toBe(true);
    expect(canSaveOpportunityType("TENDER", "FUNDING")).toBe(false);
    expect(canSaveOpportunityType("FUNDING", "TENDER")).toBe(true);
  });
});

describe("catalogue form", () => {
  it("accepts local price formats and refuses ambiguous ones", () => {
    expect(normalizePrice("1 500,50")).toBe("1500.50");
    expect(normalizePrice("1500")).toBe("1500");
    for (const value of ["1.500,50", "-1", "1e3", "abc", "1,555"]) expect(normalizePrice(value)).toBeNull();
  });

  it("builds the payload from the submitted fields", () => {
    expect(buildCataloguePayload(form({ name: "Destaque", code: "D7", place: "HOME|HERO", price: "100", credits: "10", active: "false" })))
      .toEqual({ name: "Destaque", code: "D7", surface: "HOME", slot: "HERO", price: "100", credits: "10", active: false });
    expect(buildCataloguePayload(form({ name: "X", capacity: "1.5" }))).toBeNull();
  });
});

describe("transactional email", () => {
  afterEach(() => { vi.unstubAllEnvs(); vi.unstubAllGlobals(); });

  it("reports when it is not configured", async () => {
    vi.stubEnv("RESEND_API_KEY", "");
    expect(isEmailConfigured()).toBe(false);
    await expect(sendTransactionalEmail({ to: "a@example.test", subject: "x", body: "y", idempotencyKey: "k" })).rejects.toThrow("EMAIL_PROVIDER_NOT_CONFIGURED");
  });

  it("escapes caller text and keeps the subject on one line", async () => {
    vi.stubEnv("RESEND_API_KEY", "test"); vi.stubEnv("RESEND_FROM_EMAIL", "no-reply@example.test");
    const fetchMock = vi.fn(async (_url: string, _init: RequestInit) => new Response(JSON.stringify({ id: "1" }), { status: 200 }));
    vi.stubGlobal("fetch", fetchMock);
    await sendTransactionalEmail({ to: "a@example.test", subject: "Olá\r\nBcc: x", body: "<script>1</script>", idempotencyKey: "k" });
    const sent = JSON.parse(String(fetchMock.mock.calls[0][1].body));
    expect(sent.html).not.toContain("<script>");
    expect(sent.subject).toBe("Olá Bcc: x");
    expect(escapeHtml(`"'&<>`)).toBe("&quot;&#39;&amp;&lt;&gt;");
  });
});

describe("removed and required destinations", () => {
  it("has no link to the retired partner portal", () => {
    const offenders = ["app", "components", "lib"].flatMap(files).filter((path) => /\.tsx?$/.test(path)).filter((path) => /["'`]\/parceiro(["'`/])/.test(read(path)));
    expect(offenders).toEqual([]);
  });

  it("links the legal pages from the footer and the registration form", () => {
    for (const path of ["components/footer.tsx", "components/auth-form.tsx"]) {
      expect(read(path)).toContain('href="/termos"');
      expect(read(path)).toContain('href="/privacidade"');
    }
  });
});

describe("server components", () => {
  it("never pass browser event handlers, which breaks the page for every visitor", () => {
    const offenders = ["app", "components"].flatMap(files).filter((path) => path.endsWith(".tsx"))
      .filter((path) => !/^\s*["']use client["']/.test(read(path)) && /\son(Click|Submit|Change|Error)=\{/.test(read(path)));
    expect(offenders).toEqual([]);
  });

  it("have no route loading boundary, which left half of the form submissions without confirmation", () => {
    // Next 15.5 drops the redirect of a server action when a loading.tsx boundary wraps the page.
    expect(files("app").filter((path) => /loading\.tsx$/.test(path))).toEqual([]);
  });
});
