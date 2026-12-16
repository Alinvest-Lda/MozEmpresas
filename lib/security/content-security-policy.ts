export interface ContentSecurityPolicyOptions {
  nonce: string;
  supabaseUrl?: string;
  development?: boolean;
}

function getSupabaseOrigins(value: string | undefined, development: boolean): string[] {
  if (!value) return [];

  try {
    const url = new URL(value);
    const isHttps = url.protocol === "https:";
    const isLocalHttp = development && url.protocol === "http:" &&
      (url.hostname === "localhost" || url.hostname === "127.0.0.1");
    if (!isHttps && !isLocalHttp) return [];

    const websocketOrigin = `${isHttps ? "wss:" : "ws:"}//${url.host}`;
    return [url.origin, websocketOrigin];
  } catch {
    return [];
  }
}

export function createContentSecurityPolicy({
  nonce,
  supabaseUrl,
  development = false,
}: ContentSecurityPolicyOptions): string {
  if (!/^[A-Za-z0-9+/=_-]{16,}$/.test(nonce)) {
    throw new Error("A valid CSP nonce is required.");
  }

  const scriptSources = ["'self'", `'nonce-${nonce}'`, "'strict-dynamic'"];
  if (development) scriptSources.push("'unsafe-eval'");

  const connectSources = ["'self'", ...getSupabaseOrigins(supabaseUrl, development)];

  const directives = [
    "default-src 'self'",
    `script-src ${scriptSources.join(" ")}`,
    "style-src 'self' 'unsafe-inline'",
    "img-src 'self' data: blob: https:",
    "font-src 'self' data:",
    `connect-src ${connectSources.join(" ")}`,
    "frame-src 'self'",
    "frame-ancestors 'none'",
    "form-action 'self'",
    "base-uri 'self'",
    "object-src 'none'",
    "worker-src 'self' blob:",
    "manifest-src 'self'",
    "media-src 'self' blob:",
  ];

  if (!development) directives.push("upgrade-insecure-requests");
  return directives.join("; ");
}
