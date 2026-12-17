import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const read = (path: string) => readFileSync(path, "utf8");

describe("B8-T14 atomic business and portfolio mutations", () => {
  const migration = read("supabase/migrations/20261217170000_b8_t14_atomic_business_and_portfolio_mutations.sql");
  const actions = read("lib/businesses/actions.ts");

  it("creates the business and owner membership in one SECURITY DEFINER transaction", () => {
    expect(migration).toMatch(/function public\.create_business_with_owner[\s\S]*?security definer/i);
    expect(migration).toMatch(/insert into public\.businesses[\s\S]*?insert into public\.business_members[\s\S]*?role\)\s*values\s*\([^;]*'owner'/i);
    expect(actions).toContain('rpc("create_business_with_owner"');
    expect(actions).not.toContain('from("business_members").insert({business_id:business.id');
  });

  it("updates business details and replaces portfolio media in one database transaction", () => {
    expect(migration).toMatch(/function public\.update_business_with_portfolio[\s\S]*?security definer/i);
    expect(migration).toMatch(/archived_at is null/i);
    expect(migration).toMatch(/role in \('owner','admin','operator'\)/i);
    expect(migration).toMatch(/delete from public\.business_portfolio_media[\s\S]*?insert into public\.business_portfolio_media/i);
    expect(actions).toContain('rpc("update_business_with_portfolio"');
    expect(actions).not.toContain('Os dados da empresa foram guardados, mas');
  });

  it("restricts both RPCs to authenticated callers", () => {
    expect(migration).toMatch(/revoke all on function public\.create_business_with_owner[\s\S]*?from public, anon, service_role/i);
    expect(migration).toMatch(/grant execute on function public\.create_business_with_owner[\s\S]*?to authenticated/i);
    expect(migration).toMatch(/revoke all on function public\.update_business_with_portfolio[\s\S]*?from public, anon, service_role/i);
    expect(migration).toMatch(/grant execute on function public\.update_business_with_portfolio[\s\S]*?to authenticated/i);
  });
});
