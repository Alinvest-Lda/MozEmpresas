/** Accept only absolute HTTP(S) URLs without embedded credentials or control characters. */
export function isSafeHref(value: unknown): value is string {
  if (typeof value !== "string" || value.length === 0 || value.length > 2048) return false;
  if ([...value].some(char => { const code = char.charCodeAt(0); return code <= 31 || code === 127 || char === "\\"; })) return false;
  try {
    const parsed = new URL(value);
    return (parsed.protocol === "https:" || parsed.protocol === "http:") && Boolean(parsed.hostname) && !parsed.username && !parsed.password;
  } catch { return false; }
}
export function safeHref(value: unknown): string | null { return isSafeHref(value) ? value : null; }

/** Require HTTPS for documents and externally hosted proof files. */
export function isSafeHttpsHref(value: unknown): value is string {
  return isSafeHref(value) && new URL(value).protocol === "https:";
}
