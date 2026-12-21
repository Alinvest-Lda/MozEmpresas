import { parseStrictIsoDateTime } from "@/lib/datetime/strict-iso";

export function parseMaputoProposalDate(value: string | undefined, isEnd = false): Date | null {
  if (typeof value !== "string") return null;
  const input = value.trim();
  if (!input) return null;
  const dateOnly = /^\d{4}-\d{2}-\d{2}$/.test(input);
  const normalized = dateOnly
    ? `${input}T${isEnd ? "23:59:59.999" : "00:00:00"}`
    : input;
  return parseStrictIsoDateTime(normalized, "+02:00");
}
