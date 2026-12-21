export function parseStrictIsoDateTime(value: string | null, defaultOffset = "+02:00"): Date | null {
  if (typeof value !== "string") return null;
  const input = value.trim();
  if (!input) return null;

  const match = /^(\d{4})-(\d{2})-(\d{2})(?:T(\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,3}))?)?(Z|[+-]\d{2}:?\d{2})?)?$/.exec(input);
  if (!match) return null;

  const [, yearText, monthText, dayText, hourText, minuteText, secondText, , timezone] = match;
  const year = Number(yearText);
  const month = Number(monthText);
  const day = Number(dayText);
  const hour = hourText === undefined ? 0 : Number(hourText);
  const minute = minuteText === undefined ? 0 : Number(minuteText);
  const second = secondText === undefined ? 0 : Number(secondText);

  const calendar = new Date(0);
  calendar.setUTCHours(0, 0, 0, 0);
  calendar.setUTCFullYear(year, month - 1, day);
  if (
    calendar.getUTCFullYear() !== year ||
    calendar.getUTCMonth() !== month - 1 ||
    calendar.getUTCDate() !== day ||
    hour > 23 || minute > 59 || second > 59
  ) return null;

  if (timezone) {
    if (!hourText) return null;
    if (timezone.toUpperCase() !== "Z") {
      const digits = timezone.slice(1).replace(":", "");
      const offsetHours = Number(digits.slice(0, 2));
      const offsetMinutes = Number(digits.slice(2, 4));
      if (offsetHours > 14 || offsetMinutes > 59 || (offsetHours === 14 && offsetMinutes !== 0)) return null;
    }
  }

  const hasTime = hourText !== undefined;
  const normalized = hasTime ? input : `${input}T00:00:00`;
  const zoned = timezone ? normalized : normalized + defaultOffset;
  const parsed = new Date(zoned);
  return Number.isFinite(parsed.getTime()) ? parsed : null;
}
