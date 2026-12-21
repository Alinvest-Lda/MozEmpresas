import { parseStrictIsoDateTime } from "@/lib/datetime/strict-iso";

export function parseMaputoProposalDate(value: string | undefined, isEnd = false): Date | null {
  if (!value) return null;
  const dateOnly = /^\d{4}-\d{2}-\d{2}$/.test(value);
  const normalized = dateOnly
    ? `${value}T${isEnd ? "23:59:59.999" : "00:00:00"}`
    : value;
  return parseStrictIsoDateTime(normalized, "+02:00");
}
