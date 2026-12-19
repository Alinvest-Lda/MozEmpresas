import { describe, expect, it } from "vitest";
import { canManagePartnerOpportunity } from "../lib/auth/partner-permissions";

describe("partner opportunity permissions", () => {
  it("allows the single active account owner", () => {
    expect(canManagePartnerOpportunity("owner")).toBe(true);
  });

  it.each(["manager", "member", "viewer", "billing", "admin", null, undefined, "", 1])(
    "rejects non-owner role %s",
    (role) => {
      expect(canManagePartnerOpportunity(role)).toBe(false);
    },
  );
});
