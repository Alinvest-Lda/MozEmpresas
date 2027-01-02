import type { SupabaseClient } from "@supabase/supabase-js";

/** Percentage a Super Admin adds to prices paid in money. The database applies the same one when charging. */
export async function loadPriceSurcharge(client: SupabaseClient): Promise<number> {
  const { data, error } = await client.rpc("current_price_surcharge");
  const percent = Number(data);
  // Never show a price that differs from the one charged.
  if (error || !Number.isFinite(percent)) throw new Error("PRICE_SURCHARGE_UNAVAILABLE");
  return percent;
}

/** Same rounding as price_with_surcharge() in the database, in whole cents. */
export function withSurcharge(price: number | string, percent: number): number {
  const cents = Math.round(Number(price) * 100);
  const hundredths = Math.round((100 + percent) * 100);
  return Math.floor((cents * hundredths + 5000) / 10_000) / 100;
}
