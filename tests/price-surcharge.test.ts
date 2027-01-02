import { describe, expect, it, vi } from "vitest";
import { loadPriceSurcharge, withSurcharge } from "../lib/finance/surcharge";
import type { SupabaseClient } from "@supabase/supabase-js";

describe("price surcharge", () => {
  it("rounds like the database", () => {
    expect(withSurcharge(200, 0)).toBe(200);
    expect(withSurcharge("200.00", 3)).toBe(206);
    expect(withSurcharge(333.33, 2.5)).toBe(341.66);
    expect(withSurcharge(0.5, 1)).toBe(0.51);
    expect(withSurcharge(1500, 3.33)).toBe(1549.95);
  });
  it("fails instead of showing a price without the percentage", async () => {
    const client = (result: unknown) => ({ rpc: vi.fn(async () => result) }) as unknown as SupabaseClient;
    await expect(loadPriceSurcharge(client({ data: 3, error: null }))).resolves.toBe(3);
    await expect(loadPriceSurcharge(client({ data: null, error: new Error("x") }))).rejects.toThrow("PRICE_SURCHARGE_UNAVAILABLE");
  });
});
