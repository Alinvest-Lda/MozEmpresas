import { describe, expect, it } from "vitest";
import { isOwnedCreditProofPath } from "../lib/credit-purchases/proof-path";

const owner = "00000000-0000-4000-8000-000000000001";
const other = "00000000-0000-4000-8000-000000000002";
const file = "11111111-1111-4111-8111-111111111111";

describe("isOwnedCreditProofPath", () => {
  it("accepts a UUID-named proof directly under its requester's folder", () => {
    expect(isOwnedCreditProofPath(`${owner}/${file}.pdf`, owner)).toBe(true);
    expect(isOwnedCreditProofPath(`${owner}/${file}.jpg`, owner)).toBe(true);
  });

  it("rejects paths owned by another requester", () => {
    expect(isOwnedCreditProofPath(`${other}/${file}.pdf`, owner)).toBe(false);
  });

  it("rejects traversal, nested paths and malformed UUID filenames", () => {
    expect(isOwnedCreditProofPath(`${owner}/../${file}.pdf`, owner)).toBe(false);
    expect(isOwnedCreditProofPath(`${owner}/nested/${file}.pdf`, owner)).toBe(false);
    expect(isOwnedCreditProofPath(`${owner}/not-a-uuid.pdf`, owner)).toBe(false);
  });

  it("rejects unsupported extensions and invalid requester identifiers", () => {
    expect(isOwnedCreditProofPath(`${owner}/${file}.svg`, owner)).toBe(false);
    expect(isOwnedCreditProofPath(`${owner}/${file}.pdf`, "not-a-uuid")).toBe(false);
  });
});
