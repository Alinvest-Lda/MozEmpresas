import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { PLATFORM_ROLE_PERMISSIONS } from "@/lib/auth/platform-permissions";
import { closedTrustStatuses, dateLabel, isTagActive, publicTagKeys, trustDecisions, trustErrorCode, trustErrorMessage, trustFilePath, trustStatuses } from "@/lib/businesses/trust";

const migration = readFileSync("supabase/migrations/20261231100000_business_trust_requests_and_dossiers.sql", "utf8");
const business = "20000000-0000-4000-8000-000000000001";
const id = "30000000-0000-4000-8000-000000000001";

describe("business trust", () => {
  it("never offers the internal owner classification to public pages", () => {
    expect(publicTagKeys.sort()).toEqual(["certified", "partner", "sponsor", "verified"]);
    for (const file of ["app/empresas/page.tsx", "app/empresas/[slug]/page.tsx"]) expect(readFileSync(file, "utf8")).toMatch(/\.in\("tag_key", ?publicTagKeys\)/);
  });

  it("treats an expired classification as inactive", () => {
    const now = Date.parse("2027-01-10T10:00:00Z");
    expect(isTagActive({ status: "active", expires_at: null }, now)).toBe(true);
    expect(isTagActive({ status: "active", expires_at: "2027-01-10T10:00:01Z" }, now)).toBe(true);
    expect(isTagActive({ status: "active", expires_at: "2027-01-10T10:00:00Z" }, now)).toBe(false);
    expect(isTagActive({ status: "suspended", expires_at: null }, now)).toBe(false);
  });

  it("builds storage paths the database accepts, whatever the file is called", () => {
    expect(trustFilePath(business, "Alvará 2027.pdf", false, id)).toMatch(new RegExp(`^${business}/${id}-[a-zA-Z0-9._-]+-2027\.pdf$`));
    expect(trustFilePath(business, "../../outra/x.pdf", false, id).split("/")).toHaveLength(2);
    expect(trustFilePath(business, "proposta.pdf", true, id)).toBe(`${business}/entregas/${id}-proposta.pdf`);
    expect(trustFilePath(business, "文件", false, id)).toBe(`${business}/${id}-documento`);
  });

  it("labels every status and offers decisions only while a request is being handled", () => {
    const declared = migration.match(/\('AWAITING_PAYMENT',[^)]*'CANCELLED'\)/)?.[0].match(/[A-Z_]+/g) ?? [];
    expect(declared.sort()).toEqual(Object.keys(trustStatuses).sort());
    for (const status of [...closedTrustStatuses, "AWAITING_PAYMENT", "DOCUMENTS_PENDING"]) expect(trustDecisions[status]).toBeUndefined();
  });

  it("explains database refusals and hides unknown errors", () => {
    expect(trustErrorCode("P0001: TRUST_REQUEST_NOT_CANCELLABLE")).toBe("TRUST_REQUEST_NOT_CANCELLABLE");
    expect(trustErrorMessage("<script>")).not.toContain("script");
  });

  it("keeps a calendar date on the same day in Maputo", () => {
    expect(dateLabel("2027-03-01")).toContain("01");
    expect(dateLabel(null)).toBe("—");
  });

  it("gives review access to the same roles as the database", () => {
    const roles = Object.entries(PLATFORM_ROLE_PERMISSIONS).filter(([role, keys]) => role !== "super_admin" && (keys as readonly string[]).includes("trust.review")).map(([role]) => role).sort();
    expect(roles).toEqual([...migration.matchAll(/\('(\w+)','trust\.review'\)/g)].map((match) => match[1]).sort());
  });
});
