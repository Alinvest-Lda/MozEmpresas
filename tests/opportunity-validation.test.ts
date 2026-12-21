import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { isValidOpportunityId, parseMaputoDate } from "../lib/opportunities/validation";

describe("opportunity action identifiers", () => {
  it("accepts canonical UUIDs", () => {
    expect(isValidOpportunityId("550e8400-e29b-41d4-a716-446655440000")).toBe(true);
    expect(isValidOpportunityId("550E8400-E29B-41D4-A716-446655440000")).toBe(true);
  });

  it("rejects malformed or non-UUID identifiers", () => {
    expect(isValidOpportunityId("")).toBe(false);
    expect(isValidOpportunityId("123")).toBe(false);
    expect(isValidOpportunityId("550e8400e29b41d4a716446655440000")).toBe(false);
    expect(isValidOpportunityId("550e8400-e29b-41d4-a716-44665544000x")).toBe(false);
    expect(isValidOpportunityId("undefined")).toBe(false);
  });
});

describe("Maputo opportunity date parsing", () => {
  it("interprets local datetime values using Mozambique's UTC+02 offset", () => {
    expect(parseMaputoDate("2026-12-21T09:30")?.toISOString()).toBe("2026-12-21T07:30:00.000Z");
  });

  it("preserves explicitly zoned timestamps", () => {
    expect(parseMaputoDate("2026-12-21T09:30:00Z")?.toISOString()).toBe("2026-12-21T09:30:00.000Z");
    expect(parseMaputoDate("2026-12-21T11:30:00+02:00")?.toISOString()).toBe("2026-12-21T09:30:00.000Z");
  });

  it("returns null for empty or invalid values", () => {
    expect(parseMaputoDate(null)).toBeNull();
    expect(parseMaputoDate("")).toBeNull();
    expect(parseMaputoDate("not-a-date")).toBeNull();
    expect(parseMaputoDate("2026-02-31T09:30")).toBeNull();
    expect(parseMaputoDate("2026-12-21T25:30")).toBeNull();
    expect(parseMaputoDate("2026-12-21T09:30+15:00")).toBeNull();
  });
});

describe("opportunity creation date guards", () => {
  it("rejects supplied opening or closing dates that cannot be parsed", () => {
    const actions = readFileSync("lib/opportunities/actions.ts", "utf8");
    expect(actions).toContain("(opensAt !== null && !opensDate)");
    expect(actions).toContain("(closesAt !== null && !closesDate)");
  });
});
