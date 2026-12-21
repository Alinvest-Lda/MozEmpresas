import { describe, expect, it } from "vitest";
import { parseMaputoProposalDate } from "@/lib/advertising/proposal-validation";

describe("public advertising proposal date validation", () => {
  it("interprets date-only boundaries in Maputo time", () => {
    expect(parseMaputoProposalDate("2026-11-02")?.toISOString()).toBe("2026-11-01T22:00:00.000Z");
    expect(parseMaputoProposalDate("2026-11-02", true)?.toISOString()).toBe("2026-11-02T21:59:59.999Z");
    expect(parseMaputoProposalDate(" 2026-11-02 ", true)?.toISOString()).toBe("2026-11-02T21:59:59.999Z");
  });

  it("preserves explicit offsets and applies Maputo offset to local date-times", () => {
    expect(parseMaputoProposalDate("2026-11-02T13:00")?.toISOString()).toBe("2026-11-02T11:00:00.000Z");
    expect(parseMaputoProposalDate("2026-11-02T13:00:00Z")?.toISOString()).toBe("2026-11-02T13:00:00.000Z");
  });

  it("rejects impossible calendar dates, invalid times and unsupported offsets", () => {
    expect(parseMaputoProposalDate("2026-02-31")).toBeNull();
    expect(parseMaputoProposalDate("2026-11-02T25:00")).toBeNull();
    expect(parseMaputoProposalDate("2026-11-02T13:00+15:00")).toBeNull();
    expect(parseMaputoProposalDate("not-a-date")).toBeNull();
  });
});
