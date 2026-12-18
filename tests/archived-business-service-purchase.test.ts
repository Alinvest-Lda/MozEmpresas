import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const read = (path: string) => readFileSync(path, "utf8");

describe("B8-T12 archived-business service purchase guard", () => {
  const migration = read("supabase/migrations/20261217153000_b8_t12_block_archived_business_service_purchases.sql");
  const permissions = read("lib/businesses/permissions.ts");

  it("requires an active business for both M-Pesa and credit purchases", () => {
    for (const functionName of [
      "create_mpesa_platform_service_order",
      "purchase_platform_service_with_credits",
    ]) {
      const start = migration.indexOf(`function public.${functionName}`);
      expect(start).toBeGreaterThan(-1);
      const nextFunction = migration.indexOf("create or replace function public.", start + 30);
      const body = migration.slice(start, nextFunction === -1 ? undefined : nextFunction);
      expect(body).toMatch(/from public\\.businesses\\s+(?:b\\s+)?where[\\s\\S]*?archived_at\\s+is\\s+null/i);
      expect(body).toMatch(/join public\\.businesses b on b\\.id\\s*=\\s*bm\\.business_id\\s+and b\\.archived_at\\s+is\\s+null/i);
      expect(body).toMatch(/bm\\.role in \\('owner','admin','operator'\\)/i);
    }
  });

  it("checks business archive state before accepting owner or member checkout access", () => {
    const start = permissions.indexOf("export async function canManageBusiness(");
    const end = permissions.indexOf("\\n}", start);
    const helper = permissions.slice(start, end);
    expect(helper).toContain('.is("archived_at", null)');
    expect(helper).toContain("if (!business) return false");
    expect(helper).toContain("business.owner_id === userId");
    expect(helper).toContain('from("business_members")');
  });
});
