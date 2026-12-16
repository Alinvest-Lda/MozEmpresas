/** Accept only absolute HTTP(S) URLs without embedded credentials or control characters. */
export function isSafeHref(value: unknown): value is string {
  if (typeof value !== "string" || value.length === 0 || value.length > 2048) return false;
  if (/[\\u0000-\\u001f\\u007f\\\\]/.test(value)) return false;
  try {
    const parsed = new URL(value);
    return (parsed.protocol === "https:" || parsed.protocol === "http:") &&
      Boolean(parsed.hostname) && !parsed.username && !parsed.password;
  } catch {
    return false;
  }
}

export function safeHref(value: unknown): string | null {
  return isSafeHref(value) ? value : null;
}
