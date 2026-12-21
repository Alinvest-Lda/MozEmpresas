import { parseStrictIsoDateTime } from "@/lib/datetime/strict-iso";

export function isValidOpportunityId(value: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
}

export function parseMaputoDate(value: string | null): Date | null {
  return parseStrictIsoDateTime(value, "+02:00");
}
