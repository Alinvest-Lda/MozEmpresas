import { describe, expect, it, vi } from "vitest";
import {
  checkPasswordExposure,
  PASSWORD_CHECK_UNAVAILABLE_MESSAGE,
  PASSWORD_COMPROMISED_MESSAGE,
} from "@/lib/security/password-breach";

const PASSWORD = "password";
const HASH_PREFIX = "5BAA6";
const HASH_SUFFIX = "1E4C9B93F3F0682250B6CF8331B7EE68FD8";

describe("compromised password check", () => {
  it("uses the five-character k-anonymity prefix and detects a known exposed password", async () => {
    const fetcher = vi.fn<typeof fetch>().mockResolvedValue(
      new Response(`${HASH_SUFFIX}:42\nAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA:0\n`, { status: 200 })
    );

    await expect(checkPasswordExposure(PASSWORD, fetcher)).resolves.toEqual({
      status: "compromised",
      occurrences: 42,
    });
    expect(fetcher).toHaveBeenCalledTimes(1);
    const [url, options] = fetcher.mock.calls[0];
    expect(url).toBe(`https://api.pwnedpasswords.com/range/${HASH_PREFIX}`);
    expect(url).not.toContain(HASH_SUFFIX);
    expect(options?.headers).toMatchObject({
      "Add-Padding": "true",
      "User-Agent": "MozEmpresas-Password-Security/1.0",
    });
    expect(options?.cache).toBe("no-store");
  });

  it("accepts a password whose suffix is absent from the returned range", async () => {
    const fetcher = vi.fn<typeof fetch>().mockResolvedValue(
      new Response("AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA:0\n", { status: 200 })
    );
    await expect(checkPasswordExposure(PASSWORD, fetcher)).resolves.toEqual({ status: "safe" });
  });

  it("treats a zero occurrence match as safe", async () => {
    const fetcher = vi.fn<typeof fetch>().mockResolvedValue(
      new Response(`${HASH_SUFFIX}:0\n`, { status: 200 })
    );
    await expect(checkPasswordExposure(PASSWORD, fetcher)).resolves.toEqual({ status: "safe" });
  });

  it("fails closed when the provider is unavailable or returns malformed counts", async () => {
    const unavailable = vi.fn<typeof fetch>().mockResolvedValue(new Response("", { status: 503 }));
    const malformed = vi.fn<typeof fetch>().mockResolvedValue(
      new Response(`${HASH_SUFFIX}:not-a-count\n`, { status: 200 })
    );
    const networkError = vi.fn<typeof fetch>().mockRejectedValue(new Error("network down"));

    await expect(checkPasswordExposure(PASSWORD, unavailable)).resolves.toEqual({ status: "unavailable" });
    await expect(checkPasswordExposure(PASSWORD, malformed)).resolves.toEqual({ status: "unavailable" });
    await expect(checkPasswordExposure(PASSWORD, networkError)).resolves.toEqual({ status: "unavailable" });
  });

  it("provides distinct user-safe messages for compromised and unavailable checks", () => {
    expect(PASSWORD_COMPROMISED_MESSAGE).toContain("comprometidas");
    expect(PASSWORD_CHECK_UNAVAILABLE_MESSAGE).toContain("Tente novamente");
  });
});
