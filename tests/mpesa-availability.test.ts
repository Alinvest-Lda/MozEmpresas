import { describe, expect, it } from "vitest";
import { mpesaAvailability, mpesaNumberAllowed } from "../lib/payments/mpesa-availability";

const sandbox = { environment: "sandbox", testEnabled: true, testMsisdn: "258841234567" } as const;

describe("M-Pesa availability", () => {
  it("offers nothing while the gateway is not configured", () => {
    expect(mpesaAvailability(null)).toEqual({ services: false, credits: false, testMode: false });
  });
  it("never lets a customer number pay in Sandbox", () => {
    expect(mpesaAvailability(sandbox)).toEqual({ services: true, credits: true, testMode: true });
    expect(mpesaNumberAllowed(sandbox, "258841234567")).toBe(true);
    expect(mpesaNumberAllowed(sandbox, "258851234567")).toBe(false);
  });
  it("closes Sandbox when tests are off or have no number", () => {
    for (const state of [{ ...sandbox, testEnabled: false }, { ...sandbox, testMsisdn: "" }]) {
      expect(mpesaAvailability(state)).toEqual({ services: false, credits: false, testMode: false });
      expect(mpesaNumberAllowed(state, state.testMsisdn)).toBe(false);
    }
  });
  it("opens services in production and keeps credits closed until their flow is approved", () => {
    const production = { environment: "production", testEnabled: false, testMsisdn: "" } as const;
    expect(mpesaAvailability(production)).toEqual({ services: true, credits: false, testMode: false });
    expect(mpesaNumberAllowed(production, "258851234567")).toBe(true);
  });
});
