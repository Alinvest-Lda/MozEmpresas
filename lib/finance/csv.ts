/** Spreadsheets run text that starts with these characters as a formula. */
function cell(value: unknown): string {
  if (value === null || value === undefined) return "";
  if (typeof value === "number") return String(value).replace(".", ",");
  const text = String(value).replace(/\r\n?|\n/g, " ");
  const safe = /^[\s]*[=+\-@\t]/.test(text) ? `'${text}` : text;
  return /[";]/.test(safe) ? `"${safe.replace(/"/g, '""')}"` : safe;
}

/** Semicolons and a byte order mark, so Excel in Portuguese opens the columns and accents correctly. */
export function toCsv(headers: readonly string[], rows: readonly (readonly unknown[])[]): string {
  return "\uFEFF" + [headers, ...rows].map((row) => row.map(cell).join(";")).join("\r\n") + "\r\n";
}

export function csvResponse(name: string, headers: readonly string[], rows: readonly (readonly unknown[])[]): Response {
  return new Response(toCsv(headers, rows), {
    headers: {
      "content-type": "text/csv; charset=utf-8",
      "content-disposition": `attachment; filename="mozempresas-${name}.csv"`,
      "cache-control": "private, no-store",
      "x-content-type-options": "nosniff",
    },
  });
}

export const csvDate = (value: string | null | undefined) => value
  ? new Intl.DateTimeFormat("sv-SE", { timeZone: "Africa/Maputo", dateStyle: "short", timeStyle: "short" }).format(new Date(value))
  : "";

/** Inclusive period in Maputo time. Null when a date is invalid. */
export function exportPeriod(from: string | null, to: string | null, now = new Date()): { from: string; to: string } | null {
  const today = new Intl.DateTimeFormat("sv-SE", { timeZone: "Africa/Maputo", dateStyle: "short" }).format(now);
  const start = from || `${today.slice(0, 4)}-01-01`;
  const end = to || today;
  const first = new Date(`${start}T00:00:00+02:00`);
  const last = new Date(`${end}T23:59:59.999+02:00`);
  if (![start, end].every((day) => /^\d{4}-\d{2}-\d{2}$/.test(day)) || Number.isNaN(first.getTime()) || Number.isNaN(last.getTime()) || first > last) return null;
  return { from: first.toISOString(), to: last.toISOString() };
}

/** The API returns at most 1000 rows per request. */
export async function allRows<T>(page: (first: number, last: number) => PromiseLike<{ data: T[] | null; error: unknown }>, limit = 20_000): Promise<T[]> {
  const rows: T[] = [];
  for (let first = 0; first < limit; first += 1000) {
    const { data, error } = await page(first, first + 999);
    if (error) throw new Error("EXPORT_QUERY_FAILED");
    rows.push(...(data ?? []));
    if ((data ?? []).length < 1000) return rows;
  }
  throw new Error("EXPORT_TOO_LARGE");
}
