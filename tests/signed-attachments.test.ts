import { describe, expect, it, vi } from "vitest";
import type { SupabaseClient } from "@supabase/supabase-js";
import { createSignedStorageUrlMap } from "../lib/storage/signed-attachments";

function mockStorage(options?: { failPaths?: string[] }) {
  const createSignedUrl = vi.fn(async (path: string, ttl: number) => ({
    data: options?.failPaths?.includes(path)
      ? null
      : { signedUrl: `https://storage.test/signed/${encodeURIComponent(path)}` },
    error: options?.failPaths?.includes(path) ? new Error("not authorized") : null,
  }));
  const from = vi.fn((_bucket: string) => ({ createSignedUrl }));
  const client = { storage: { from } } as unknown as SupabaseClient;
  return { client, from, createSignedUrl };
}

describe("createSignedStorageUrlMap", () => {
  it("deduplicates paths and creates one-hour signed URLs in the requested private bucket", async () => {
    const mock = mockStorage();
    const result = await createSignedStorageUrlMap(
      mock.client,
      "publication-media",
      ["user-1/opportunity/a.pdf", "user-1/opportunity/a.pdf", "user-1/opportunity/b.pdf"],
    );

    expect(mock.from).toHaveBeenCalledTimes(2);
    expect(mock.from).toHaveBeenNthCalledWith(1, "publication-media");
    expect(mock.from).toHaveBeenNthCalledWith(2, "publication-media");
    expect(mock.createSignedUrl).toHaveBeenCalledTimes(2);
    expect(mock.createSignedUrl).toHaveBeenCalledWith("user-1/opportunity/a.pdf", 3600);
    expect(result.size).toBe(2);
    expect(result.get("user-1/opportunity/a.pdf")).toContain("/signed/");
  });

  it("omits paths denied by Storage RLS without exposing an unsigned URL", async () => {
    const mock = mockStorage({ failPaths: ["user-2/opportunity/private.pdf"] });
    const result = await createSignedStorageUrlMap(
      mock.client,
      "publication-media",
      ["user-1/opportunity/public.pdf", "user-2/opportunity/private.pdf"],
    );

    expect(result.size).toBe(1);
    expect(result.has("user-1/opportunity/public.pdf")).toBe(true);
    expect(result.has("user-2/opportunity/private.pdf")).toBe(false);
  });

  it("does not call Storage when no usable paths are supplied", async () => {
    const mock = mockStorage();
    const result = await createSignedStorageUrlMap(
      mock.client,
      "listing-media",
      ["", "  "],
    );

    expect(mock.from).not.toHaveBeenCalled();
    expect(result.size).toBe(0);
  });
});
