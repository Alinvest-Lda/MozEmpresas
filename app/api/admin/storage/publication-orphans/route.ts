import { NextResponse } from "next/server";
import { getSuperAdminContext } from "@/lib/auth/super-admin";

export const dynamic = "force-dynamic";

const BUCKETS = ["publication-media", "listing-media"] as const;
type ManagedBucket = (typeof BUCKETS)[number];
type CleanupObject = { bucket_id: ManagedBucket; storage_path: string };

const MAX_SCAN = 500;
const MAX_DELETE = 100;
const MAX_BODY_BYTES = 16 * 1024;
const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const SAFE_FILENAME_PATTERN = /^[A-Za-z0-9._-]{1,140}$/;

function isUuid(value: string) {
  return UUID_PATTERN.test(value);
}

function isStoragePathForBucket(bucket: ManagedBucket, path: string) {
  const segments = path.split("/");
  if (bucket === "publication-media") {
    if (segments.length !== 4) return false;
    if (!isUuid(segments[0]) || !["opportunity", "contest"].includes(segments[1]) || !isUuid(segments[2])) return false;
  } else {
    if (segments.length !== 3 || !isUuid(segments[0]) || !isUuid(segments[1])) return false;
  }

  const fileSegment = segments[segments.length - 1];
  const fileId = fileSegment.slice(0, 36);
  const separator = fileSegment[36];
  const fileName = fileSegment.slice(37);
  return isUuid(fileId) && separator === "-" && SAFE_FILENAME_PATTERN.test(fileName);
}

function isCleanupObject(value: unknown): value is CleanupObject {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const candidate = value as Record<string, unknown>;
  if (candidate.bucket_id !== "publication-media" && candidate.bucket_id !== "listing-media") return false;
  if (typeof candidate.storage_path !== "string") return false;
  return isStoragePathForBucket(candidate.bucket_id, candidate.storage_path);
}

function unavailable() {
  return NextResponse.json({ error: "PUBLICATION_STORAGE_RECONCILIATION_UNAVAILABLE" }, {
    status: 503,
    headers: { "Cache-Control": "no-store" },
  });
}

async function consumeLimit(supabase: Awaited<ReturnType<typeof getSuperAdminContext>>["supabase"], scope: string, limit: number) {
  const { data, error } = await supabase.rpc("consume_admin_storage_rate_limit", {
    p_scope: scope,
    p_limit: limit,
    p_window_seconds: 60,
  });
  if (error || typeof data !== "boolean") return null;
  return data;
}

function rateLimited() {
  return NextResponse.json({ error: "TOO_MANY_REQUESTS" }, {
    status: 429,
    headers: { "Retry-After": "60", "Cache-Control": "no-store" },
  });
}

export async function GET() {
  const { supabase, authorized } = await getSuperAdminContext();
  if (!authorized) return NextResponse.json({ error: "SUPER_ADMIN_REQUIRED" }, { status: 403 });
  const allowed = await consumeLimit(supabase, "publication-orphan-scan", 20);
  if (allowed === null) return unavailable();
  if (!allowed) return rateLimited();

  const { data, error } = await supabase.rpc("admin_list_publication_storage_orphans", {
    p_limit: MAX_SCAN + 1,
  });
  if (error || !data) return unavailable();

  return NextResponse.json({
    candidates: data.slice(0, MAX_SCAN).map((row: { bucket_id: string; storage_path: string; created_at: string; size_bytes: number | null }) => ({
      bucket_id: row.bucket_id,
      storage_path: row.storage_path,
      created_at: row.created_at,
      size_bytes: row.size_bytes === null ? null : Number(row.size_bytes),
    })),
    has_more: data.length > MAX_SCAN,
    minimum_age_hours: 24,
  }, { headers: { "Cache-Control": "no-store" } });
}

export async function POST(request: Request) {
  const { supabase, authorized } = await getSuperAdminContext();
  if (!authorized) return NextResponse.json({ error: "SUPER_ADMIN_REQUIRED" }, { status: 403 });
  const allowed = await consumeLimit(supabase, "publication-orphan-cleanup", 5);
  if (allowed === null) return unavailable();
  if (!allowed) return rateLimited();

  const declaredLength = Number(request.headers.get("content-length") ?? 0);
  if (Number.isFinite(declaredLength) && declaredLength > MAX_BODY_BYTES) {
    return NextResponse.json({ error: "PAYLOAD_TOO_LARGE" }, { status: 413 });
  }

  let rawBody: string;
  try {
    rawBody = await request.text();
  } catch {
    return NextResponse.json({ error: "INVALID_JSON" }, { status: 400 });
  }
  if (new TextEncoder().encode(rawBody).byteLength > MAX_BODY_BYTES) {
    return NextResponse.json({ error: "PAYLOAD_TOO_LARGE" }, { status: 413 });
  }

  let body: unknown;
  try {
    body = JSON.parse(rawBody);
  } catch {
    return NextResponse.json({ error: "INVALID_JSON" }, { status: 400 });
  }
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    return NextResponse.json({ error: "INVALID_PAYLOAD" }, { status: 400 });
  }

  const input = body as Record<string, unknown>;
  if (input.confirm !== true || !Array.isArray(input.objects) ||
      input.objects.length < 1 || input.objects.length > MAX_DELETE ||
      !input.objects.every(isCleanupObject)) {
    return NextResponse.json({ error: "INVALID_CLEANUP_SELECTION" }, { status: 400 });
  }

  const uniqueObjects = [...new Map((input.objects as CleanupObject[]).map((item) => [
    item.bucket_id + ":" + item.storage_path,
    item,
  ])).values()];

  const { data: candidates, error: candidateError } = await supabase.rpc("admin_list_publication_storage_orphans", {
    p_limit: MAX_SCAN,
  });
  if (candidateError || !candidates) return unavailable();

  // The Storage RLS delete policy independently repeats the age and no-reference
  // checks, protecting against a publication completing after this scan.
  const eligible = new Set<string>(candidates.map((row: { bucket_id: string; storage_path: string }) =>
    row.bucket_id + ":" + row.storage_path
  ));
  const safeObjects = uniqueObjects.filter((item) => eligible.has(item.bucket_id + ":" + item.storage_path));
  if (!safeObjects.length) {
    return NextResponse.json({ deleted: 0, skipped: uniqueObjects.length }, {
      headers: { "Cache-Control": "no-store" },
    });
  }

  let deletedCount = 0;
  for (const bucket of BUCKETS) {
    const bucketPaths = safeObjects.filter((item) => item.bucket_id === bucket).map((item) => item.storage_path);
    if (!bucketPaths.length) continue;

    const { error: startAuditError } = await supabase.rpc("admin_log_publication_attachment_cleanup", {
      p_bucket: bucket,
      p_action: "PUBLICATION_ATTACHMENT_ORPHAN_CLEANUP_REQUESTED",
      p_storage_paths: bucketPaths,
      p_deleted_count: 0,
    });
    if (startAuditError) return unavailable();

    const { data, error } = await supabase.storage.from(bucket).remove(bucketPaths);
    if (error) {
      return NextResponse.json({ error: "STORAGE_CLEANUP_FAILED", deleted: deletedCount }, {
        status: 502,
        headers: { "Cache-Control": "no-store" },
      });
    }

    const deletedPaths = (data ?? []).map((item) => item.name).filter(Boolean);
    const { error: auditError } = await supabase.rpc("admin_log_publication_attachment_cleanup", {
      p_bucket: bucket,
      p_action: "PUBLICATION_ATTACHMENT_ORPHANS_REMOVED",
      p_storage_paths: deletedPaths,
      p_deleted_count: deletedPaths.length,
    });
    deletedCount += deletedPaths.length;
    if (auditError) {
      return NextResponse.json({ error: "CLEANUP_COMPLETED_AUDIT_FAILED", deleted: deletedCount }, {
        status: 502,
        headers: { "Cache-Control": "no-store" },
      });
    }
  }

  return NextResponse.json({
    deleted: deletedCount,
    skipped: uniqueObjects.length - deletedCount,
  }, { headers: { "Cache-Control": "no-store" } });
}
