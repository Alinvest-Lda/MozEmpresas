import { describe, expect, it } from "vitest";
import { readBoundedJson } from "../lib/security/request-body";

describe("readBoundedJson", () => {
  it("parses a valid JSON body within the byte limit", async () => {
    const request = new Request("https://example.test", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ message: "hello" }),
    });
    await expect(readBoundedJson(request, 128)).resolves.toEqual({
      ok: true,
      value: { message: "hello" },
    });
  });

  it("rejects a declared body length above the limit", async () => {
    const request = new Request("https://example.test", {
      method: "POST",
      headers: { "content-length": "129" },
      body: "{}",
    });
    await expect(readBoundedJson(request, 128)).resolves.toEqual({
      ok: false,
      reason: "too_large",
    });
  });

  it("rejects an oversized streamed body even without a declared length", async () => {
    const request = new Request("https://example.test", {
      method: "POST",
      body: new ReadableStream({
        start(controller) {
          controller.enqueue(new TextEncoder().encode(JSON.stringify({ value: "x".repeat(200) })));
          controller.close();
        },
      }),
      duplex: "half",
    } as RequestInit);
    await expect(readBoundedJson(request, 64)).resolves.toEqual({
      ok: false,
      reason: "too_large",
    });
  });

  it("rejects malformed JSON", async () => {
    const request = new Request("https://example.test", { method: "POST", body: "{" });
    await expect(readBoundedJson(request, 64)).resolves.toEqual({
      ok: false,
      reason: "invalid_json",
    });
  });

  it("rejects an empty body", async () => {
    const request = new Request("https://example.test", { method: "POST" });
    await expect(readBoundedJson(request, 64)).resolves.toEqual({
      ok: false,
      reason: "invalid_json",
    });
  });
});
