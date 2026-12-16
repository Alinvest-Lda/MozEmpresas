import { describe, expect, it } from "vitest";
import { readJsonWithLimit } from "@/lib/security/request-body";

describe("bounded JSON request reader", () => {
  it("accepts valid JSON within the byte limit", async () => {
    const request = new Request("https://example.test/api", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ message: "hello" }),
    });

    await expect(readJsonWithLimit(request, 100)).resolves.toEqual({
      ok: true,
      value: { message: "hello" },
    });
  });

  it("rejects a request whose declared content length exceeds the limit", async () => {
    const request = new Request("https://example.test/api", {
      method: "POST",
      headers: { "content-type": "application/json", "content-length": "1000" },
      body: "{}",
    });

    await expect(readJsonWithLimit(request, 10)).resolves.toEqual({
      ok: false,
      reason: "too_large",
    });
  });

  it("enforces the limit when content length is absent", async () => {
    const request = new Request("https://example.test/api", {
      method: "POST",
      body: JSON.stringify({ message: "this is too long" }),
    });

    await expect(readJsonWithLimit(request, 5)).resolves.toEqual({
      ok: false,
      reason: "too_large",
    });
  });

  it("rejects malformed JSON", async () => {
    const request = new Request("https://example.test/api", {
      method: "POST",
      body: "{",
    });

    await expect(readJsonWithLimit(request, 10)).resolves.toEqual({
      ok: false,
      reason: "invalid",
    });
  });
});
