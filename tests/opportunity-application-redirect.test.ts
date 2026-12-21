import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

describe("opportunity application redirect", () => {
  const actions = readFileSync("lib/opportunities/actions.ts", "utf8");
  const applyAction = actions.slice(
    actions.indexOf("export async function applyToOpportunity"),
    actions.indexOf("export async function createOpportunity"),
  );

  it("does not trust a client-supplied slug after application submission", () => {
    expect(applyAction).toContain('.select("slug")');
    expect(applyAction).toContain('.eq("id", opportunityId)');
    expect(applyAction).toContain('!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(opportunity.slug)');
    expect(applyAction).toContain('encodeURIComponent(opportunity.slug)');
    expect(applyAction).not.toContain('formData.get("slug")');
  });

  it("falls back to the opportunities index if the server-side slug is unavailable", () => {
    expect(applyAction).toContain('redirect("/oportunidades?application=submitted")');
  });
});
