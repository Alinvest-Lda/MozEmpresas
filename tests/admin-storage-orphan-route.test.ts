import { randomUUID } from "node:crypto";
import { beforeEach, describe, expect, it, vi } from "vitest";

const authMocks = vi.hoisted(() => ({
  getSuperAdminContext: vi.fn(),
}));

vi.mock("@/lib/auth/super-admin", () => authMocks);

import { GET, POST } from "../app/api/admin/storage/publication-orphans/route";

const owner = randomUUID();
const resource = randomUUID();
const objectId = randomUUID();
const storagePath = `${owner}/opportunity/${resource}/${objectId}-evidence.pdf`;

function setup(options?: {
  authorized?: boolean;
  rateLimit?: boolean | null;
  candidates?: Array<{ bucket_id: string; storage_path: string; created_at: string; size_bytes: number | null }>;
  removeError?: boolean;
  auditErrorAt?: number;
}) {
  let auditCalls = 0;
  const rpc = vi.fn(async (name: string, _args?: Record<string, unknown>) => {
    if (name === "consume_admin_storage_rate_limit") {
      return { data: options?.rateLimit === undefined ? true : options.rateLimit, error: null };
    }
    if (name === "admin_list_publication_storage_orphans") {
      return { data: options?.candidates ?? [], error: null };
    }
    if (name === "admin_log_publication_attachment_cleanup") {
      auditCalls += 1;
      return {
        data: null,
        error: options?.auditErrorAt === auditCalls ? new Error("audit unavailable") : null,
      };
    }
    return { data: null, error: new Error("unexpected RPC: " + name) };
  });
  const remove = vi.fn(async (paths: string[]) => ({
    data: options?.removeError ? null : paths.map((name) => ({ name })),
    error: options?.removeError ? new Error("storage unavailable") : null,
  }));
  const from = vi.fn(() => ({ remove }));
  const supabase = { rpc, storage: { from } };
  authMocks.getSuperAdminContext.mockResolvedValue({
    supabase,
    authorized: options?.authorized ?? true,
    user: { id: owner },
  });
  return { rpc, remove, from };
}

function cleanupRequest(body: unknown, headers?: HeadersInit) {
  const requestHeaders = new Headers(headers);
  requestHeaders.set("content-type", "application/json");
  return new Request("https://example.test/api/admin/storage/publication-orphans", {
    method: "POST",
    headers: requestHeaders,
    body: JSON.stringify(body),
  });
}

describe("admin private-storage orphan reconciliation API", () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it("fails closed for non-admin scans without querying storage metadata", async () => {
    const mock = setup({ authorized: false });
    const response = await GET();
    expect(response.status).toBe(403);
    expect(await response.json()).toEqual({ error: "SUPER_ADMIN_REQUIRED" });
    expect(mock.rpc).not.toHaveBeenCalled();
  });

  it("fails closed when the scan rate-limit service is unavailable", async () => {
    const mock = setup({ rateLimit: null });
    const response = await GET();
    expect(response.status).toBe(503);
    expect((await response.json()).error).toBe("PUBLICATION_STORAGE_RECONCILIATION_UNAVAILABLE");
    expect(mock.rpc).toHaveBeenCalledTimes(1);
  });

  it("returns a bounded, uncached scan and normalises byte counts", async () => {
    const mock = setup({
      candidates: [{
        bucket_id: "publication-media",
        storage_path: storagePath,
        created_at: "2026-12-01T10:00:00.000Z",
        size_bytes: "2048" as unknown as number,
      }],
    });
    const response = await GET();
    const payload = await response.json();
    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toBe("no-store");
    expect(mock.rpc).toHaveBeenNthCalledWith(1, "consume_admin_storage_rate_limit", {
      p_scope: "publication-orphan-scan", p_limit: 20, p_window_seconds: 60,
    });
    expect(mock.rpc).toHaveBeenNthCalledWith(2, "admin_list_publication_storage_orphans", { p_limit: 501 });
    expect(payload.candidates[0].size_bytes).toBe(2048);
    expect(payload.minimum_age_hours).toBe(24);
  });

  it("rejects malformed, unconfirmed and out-of-scope cleanup selections", async () => {
    const mock = setup();
    const invalid = [
      cleanupRequest({ confirm: false, objects: [{ bucket_id: "publication-media", storage_path: storagePath }] }),
      cleanupRequest({ confirm: true, objects: [{ bucket_id: "public", storage_path: storagePath }] }),
      cleanupRequest({ confirm: true, objects: [{ bucket_id: "publication-media", storage_path: "../private.pdf" }] }),
      new Request("https://example.test/api/admin/storage/publication-orphans", { method: "POST", body: "{" }),
    ];
    const responses = await Promise.all(invalid.map((request) => POST(request)));
    expect(responses.map((response) => response.status)).toEqual([400, 400, 400, 400]);
    expect(mock.from).not.toHaveBeenCalled();
  });

  it("rechecks eligibility, deduplicates objects and audits both sides of deletion", async () => {
    const mock = setup({
      candidates: [{
        bucket_id: "publication-media",
        storage_path: storagePath,
        created_at: "2026-12-01T10:00:00.000Z",
        size_bytes: 2048,
      }],
    });
    const response = await POST(cleanupRequest({
      confirm: true,
      objects: [
        { bucket_id: "publication-media", storage_path: storagePath },
        { bucket_id: "publication-media", storage_path: storagePath },
      ],
    }));
    const payload = await response.clone().json();
    expect(response.status, JSON.stringify({ payload, storagePath })).toBe(200);
    expect(payload).toEqual({ deleted: 1, skipped: 0 });
    expect(mock.from).toHaveBeenCalledOnce();
    expect(mock.from).toHaveBeenCalledWith("publication-media");
    expect(mock.remove).toHaveBeenCalledOnce();
    expect(mock.remove).toHaveBeenCalledWith([storagePath]);
    const auditCalls = mock.rpc.mock.calls.filter(([name]) => name === "admin_log_publication_attachment_cleanup");
    expect(auditCalls).toHaveLength(2);
    expect(auditCalls[0][1]).toMatchObject({
      p_action: "PUBLICATION_ATTACHMENT_ORPHAN_CLEANUP_REQUESTED",
      p_storage_paths: [storagePath],
      p_deleted_count: 0,
    });
    expect(auditCalls[1][1]).toMatchObject({
      p_action: "PUBLICATION_ATTACHMENT_ORPHANS_REMOVED",
      p_storage_paths: [storagePath],
      p_deleted_count: 1,
    });
  });

  it("skips objects that are no longer orphan candidates at deletion time", async () => {
    const mock = setup({ candidates: [] });
    const response = await POST(cleanupRequest({
      confirm: true,
      objects: [{ bucket_id: "publication-media", storage_path: storagePath }],
    }));
    const payload = await response.clone().json();
    expect(response.status, JSON.stringify(payload)).toBe(200);
    expect(payload).toEqual({ deleted: 0, skipped: 1 });
    expect(mock.from).not.toHaveBeenCalled();
  });

  it("reports partial failure when Storage refuses deletion and preserves the request audit", async () => {
    const mock = setup({
      candidates: [{
        bucket_id: "publication-media",
        storage_path: storagePath,
        created_at: "2026-12-01T10:00:00.000Z",
        size_bytes: 2048,
      }],
      removeError: true,
    });
    const response = await POST(cleanupRequest({
      confirm: true,
      objects: [{ bucket_id: "publication-media", storage_path: storagePath }],
    }));
    const payload = await response.clone().json();
    expect(response.status, JSON.stringify(payload)).toBe(502);
    expect(payload).toMatchObject({ error: "STORAGE_CLEANUP_FAILED", deleted: 0 });
    expect(mock.rpc.mock.calls.filter(([name]) => name === "admin_log_publication_attachment_cleanup")).toHaveLength(1);
  });
});
