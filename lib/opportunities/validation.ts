export function isValidOpportunityId(value: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
}

export function parseMaputoDate(value: string | null): Date | null {
  if (!value) return null;
  const hasTimezone = /(?:Z|[+-]\\d{2}:?\\d{2})$/i.test(value);
  const parsed = new Date(hasTimezone ? value : value + "+02:00");
  return Number.isFinite(parsed.getTime()) ? parsed : null;
}
