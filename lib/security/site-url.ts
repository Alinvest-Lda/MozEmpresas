/** Canonical public origin for auth links and invitations. Never trust request Origin in production. */
export function getSiteUrl(requestOrigin?: string | null): string {
  const configured = process.env.NEXT_PUBLIC_SITE_URL?.trim();
  const candidate = process.env.NODE_ENV === "production" ? configured : configured || requestOrigin || "http://localhost:3000";
  if (!candidate) throw new Error("NEXT_PUBLIC_SITE_URL must be configured in production.");
  let parsed: URL;
  try { parsed = new URL(candidate); } catch { throw new Error("NEXT_PUBLIC_SITE_URL is invalid."); }
  if ((parsed.protocol !== "https:" && parsed.protocol !== "http:") || !parsed.hostname || parsed.username || parsed.password) {
    throw new Error("NEXT_PUBLIC_SITE_URL must be an absolute HTTP(S) URL without credentials.");
  }
  return parsed.origin;
}
