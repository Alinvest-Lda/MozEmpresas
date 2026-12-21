const HIBP_RANGE_URL = "https://api.pwnedpasswords.com/range/";
const HIBP_USER_AGENT = "MozEmpresas-Password-Security/1.0";

export type PasswordExposureResult =
  | { status: "safe" }
  | { status: "compromised"; occurrences: number }
  | { status: "unavailable" };

/**
 * Checks a password against Pwned Passwords using k-anonymity.
 * Only the first five SHA-1 hex characters leave this server; the full
 * password and full hash are never sent to the provider.
 */
export async function checkPasswordExposure(
  password: string,
  fetcher: typeof fetch = fetch
): Promise<PasswordExposureResult> {
  try {
    const digest = await crypto.subtle.digest(
      "SHA-1",
      new TextEncoder().encode(password)
    );
    const hash = Array.from(new Uint8Array(digest), byte =>
      byte.toString(16).padStart(2, "0")
    ).join("").toUpperCase();
    const prefix = hash.slice(0, 5);
    const suffix = hash.slice(5);

    const response = await fetcher(HIBP_RANGE_URL + prefix, {
      method: "GET",
      headers: {
        "Add-Padding": "true",
        "User-Agent": HIBP_USER_AGENT,
      },
      cache: "no-store",
      signal: AbortSignal.timeout(5000),
    });
    if (!response.ok) return { status: "unavailable" };

    const body = await response.text();
    const match = body.split(/\r?\n/).find(line =>
      line.slice(0, line.indexOf(":")).trim().toUpperCase() === suffix
    );
    if (!match) return { status: "safe" };

    const occurrences = Number(match.slice(match.indexOf(":") + 1).trim());
    if (!Number.isSafeInteger(occurrences) || occurrences < 0) {
      return { status: "unavailable" };
    }
    return occurrences > 0
      ? { status: "compromised", occurrences }
      : { status: "safe" };
  } catch {
    return { status: "unavailable" };
  }
}

export const PASSWORD_COMPROMISED_MESSAGE =
  "Esta password consta em registos públicos de credenciais comprometidas. Escolha uma password diferente.";
export const PASSWORD_CHECK_UNAVAILABLE_MESSAGE =
  "Não foi possível verificar a segurança da password neste momento. Tente novamente dentro de instantes.";
