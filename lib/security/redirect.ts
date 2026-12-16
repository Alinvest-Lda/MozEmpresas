/** Validate a same-origin, root-relative redirect before passing it to Next redirect(). */
export function safeInternalRedirect(value: unknown): string | null {
  if (typeof value !== "string" || value.length === 0 || value.length > 2048) return null;
  if ([...value].some(char => { const code = char.charCodeAt(0); return code <= 31 || code === 127 || char === "\\"; }) || !value.startsWith("/") || value.startsWith("//")) return null;
  try {
    const base = new URL("https://internal.invalid");
    const target = new URL(value, base);
    if (target.origin !== base.origin || target.pathname.startsWith("//")) return null;
    return value;
  } catch { return null; }
}
