import { describe, expect, it } from "vitest";
import { adEventSchema, isEligibleCampaign, isValidAdSurfaceSlot, type AdEventPayload, type CampaignEligibility } from "../lib/advertising/event-validation";

const validPayload: AdEventPayload = {
  visitorKey: "visitor-key-123456789",
  campaignSource: "business",
  campaignId: "9b2b6a1a-6d8c-4a37-9bb8-7b11d7d3f451",
  surface: "HOME",
  slot: "HERO",
  eventType: "IMPRESSION",
};

const eligibleCampaign: CampaignEligibility = {
  status: "ACTIVE",
  starts_at: "2026-10-01T00:00:00.000Z",
  ends_at: "2026-11-01T00:00:00.000Z",
  slot: "HERO",
  surface: "HOME",
};

const now = new Date("2026-10-27T12:00:00.000Z");

describe("adEventSchema", () => {
  it("accepts a valid impression payload", () => {
    expect(adEventSchema.safeParse(validPayload).success).toBe(true);
  });

  it("rejects short visitor keys and invalid event enums", () => {
    expect(adEventSchema.safeParse({ ...validPayload, visitorKey: "short" }).success).toBe(false);
    expect(adEventSchema.safeParse({ ...validPayload, visitorKey: "                " }).success).toBe(false);
    expect(adEventSchema.parse({ ...validPayload, visitorKey: "  visitor-key-123456789  " }).visitorKey).toBe("visitor-key-123456789");
    expect(adEventSchema.safeParse({ ...validPayload, eventType: "VIEW" }).success).toBe(false);
  });

  it("rejects invalid campaign IDs and non-string context values", () => {
    expect(adEventSchema.safeParse({ ...validPayload, campaignId: "not-a-uuid" }).success).toBe(false);
    expect(adEventSchema.safeParse({ ...validPayload, context: { page: 42 } }).success).toBe(false);
  });
});

describe("isEligibleCampaign", () => {
  it("accepts an active campaign within its publication window", () => {
    expect(isEligibleCampaign(eligibleCampaign, validPayload, now)).toBe(true);
  });

  it("rejects missing, inactive, or invalid campaigns", () => {
    expect(isEligibleCampaign(null, validPayload, now)).toBe(false);
    expect(isEligibleCampaign({ ...eligibleCampaign, status: "PAUSED" }, validPayload, now)).toBe(false);
    expect(isEligibleCampaign({ ...eligibleCampaign, starts_at: "invalid" }, validPayload, now)).toBe(false);
  });

  it("rejects campaigns before their start or at/after their end", () => {
    expect(isEligibleCampaign({ ...eligibleCampaign, starts_at: "2026-10-27T12:00:01.000Z" }, validPayload, now)).toBe(false);
    expect(isEligibleCampaign({ ...eligibleCampaign, ends_at: "2026-10-27T12:00:00.000Z" }, validPayload, now)).toBe(false);
  });

  it("rejects mismatched slots and surfaces", () => {
    expect(isEligibleCampaign({ ...eligibleCampaign, slot: "BILLBOARD" }, validPayload, now)).toBe(false);
    expect(isEligibleCampaign({ ...eligibleCampaign, surface: "DIRECTORY" }, validPayload, now)).toBe(false);
  });

  it("rejects a known slot on the wrong public surface", () => {
    expect(isEligibleCampaign(eligibleCampaign, { ...validPayload, surface: "HOME", slot: "CONTEXT" }, now)).toBe(false);
  });

  it("enforces the complete canonical surface-to-slot inventory", () => {
    const allowed = {
      HOME: ["HERO", "BILLBOARD", "EXCLUSIVE"],
      DIRECTORY: ["BILLBOARD", "FEATURED", "INFEED", "CONTEXT"],
      MARKETPLACE: ["BILLBOARD", "FEATURED", "EXCLUSIVE", "INFEED"],
      OPPORTUNITIES: ["BILLBOARD", "FEATURED", "INFEED"],
    } as const;
    const surfaces = ["HOME", "DIRECTORY", "MARKETPLACE", "OPPORTUNITIES"] as const;
    const slots = ["HERO", "BILLBOARD", "EXCLUSIVE", "FEATURED", "INFEED", "CONTEXT"] as const;

    for (const surface of surfaces) {
      for (const slot of slots) {
        expect(isValidAdSurfaceSlot(surface, slot)).toBe(
          (allowed[surface] as readonly string[]).includes(slot),
        );
      }
    }
  });

  it("rejects incompatible surface and slot pairs before campaign lookup", () => {
    expect(adEventSchema.safeParse({ ...validPayload, surface: "HOME", slot: "CONTEXT" }).success).toBe(false);
    expect(adEventSchema.safeParse({ ...validPayload, surface: "OPPORTUNITIES", slot: "EXCLUSIVE" }).success).toBe(false);
    expect(adEventSchema.safeParse({ ...validPayload, surface: "MARKETPLACE", slot: "HERO" }).success).toBe(false);
  });

  it("rejects malformed event context with excessive keys or oversized values", () => {
    const tooManyKeys = Object.fromEntries(Array.from({ length: 21 }, (_, i) => [`k${i}`, "v"]));
    expect(adEventSchema.safeParse({ ...validPayload, context: tooManyKeys }).success).toBe(false);
    expect(adEventSchema.safeParse({ ...validPayload, context: { page: "x".repeat(161) } }).success).toBe(false);
    expect(adEventSchema.safeParse({ ...validPayload, visitorKey: "v".repeat(121) }).success).toBe(false);
  });

  it("rejects campaigns without a canonical slot or surface", () => {
    expect(isEligibleCampaign({ ...eligibleCampaign, slot: null, surface: null }, validPayload, now)).toBe(false);
    expect(isEligibleCampaign({ ...eligibleCampaign, slot: null }, validPayload, now)).toBe(false);
    expect(isEligibleCampaign({ ...eligibleCampaign, surface: null }, validPayload, now)).toBe(false);
  });
});
