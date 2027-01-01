import { parseStrictIsoDateTime } from "@/lib/datetime/strict-iso";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export const CAMPAIGN_START_GRACE_MS = 5 * 60_000;

export function isUuid(value: string): boolean {
  return UUID.test(value);
}

export function parseMaputoLocalDateTime(value: string): string | null {
  return parseStrictIsoDateTime(value, "+02:00")?.toISOString() ?? null;
}

export function parseMaputoCampaignStart(value: string, now = new Date()): string | null {
  const parsed = parseMaputoLocalDateTime(value);
  if (!parsed) return null;
  const start = new Date(parsed).getTime();
  if (start >= now.getTime()) return parsed;
  // Choosing the current time means "now", even if filling in the form took a few minutes.
  return now.getTime() - start <= CAMPAIGN_START_GRACE_MS ? now.toISOString() : null;
}

export function maputoDateTimeLocalInputValue(now = new Date()): string {
  const roundedNow = new Date(Math.ceil(now.getTime() / 60000) * 60000);
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Africa/Maputo",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).formatToParts(roundedNow);
  const values = Object.fromEntries(parts.map(part => [part.type, part.value]));
  return `${values.year}-${values.month}-${values.day}T${values.hour}:${values.minute}`;
}

export function normalizeCampaignTargets(values: readonly unknown[], maxItems = 10): string[] | null {
  if (values.length > maxItems) return null;
  const normalized: string[] = [];
  for (const value of values) {
    if (typeof value !== "string") return null;
    const item = value.trim();
    if (!item || item.length > 120) return null;
    if (!normalized.includes(item)) normalized.push(item);
  }
  return normalized;
}

export function calculateCampaignPrice(
  basePrice: unknown,
  locations: readonly string[],
  categories: readonly string[],
): number | null {
  if (basePrice === null || basePrice === undefined || basePrice === "") return null;
  const base = Number(basePrice);
  if (!Number.isFinite(base) || base < 0) return null;
  const factor = 1 + (locations.length ? 0.1 : 0) + (categories.length ? 0.1 : 0);
  return Number((base * factor).toFixed(2));
}
export function calculateCampaignCredits(
  baseCredits: unknown,
  locations: readonly string[],
  categories: readonly string[],
): number | null {
  if (baseCredits === null || baseCredits === undefined || baseCredits === "") return null;
  const base = Number(baseCredits);
  if (!Number.isFinite(base) || base < 0) return null;
  const factor = 1 + (locations.length ? 0.1 : 0) + (categories.length ? 0.1 : 0);
  return Math.ceil(Number((base * factor).toFixed(2)));
}
