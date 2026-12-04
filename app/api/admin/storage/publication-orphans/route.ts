import { NextResponse } from "next/server";
import { getSuperAdminContext } from "@/lib/auth/super-admin";

export const dynamic = "force-dynamic";

const BUCKET = "publication-media";
const MAX_SCAN = 500;
const MAX_DELETE = 100;
const MAX_BODY_BYTES = 16 * 1024;

const pathPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\/(?:opportunity|contest)\/[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\/[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}-[A-Za-z0-9._-]{1,140}$/i;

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

  const { data, error } = await supabase.rpc("admin_list_publication_attachment_orphans", {
    p_limit: MAX_SCAN + 1,
  });
  if (error || !data) return unavailable();

  return NextResponse.json({
    candidates: data.slice(0, MAX_SCAN).map((row: { storage_path: string; created_at: string; size_bytes: number | null }) => ({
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
  if (input.confirm !== true || !Array.isArray(input.storage_paths) ||
      input.storage_paths.length < 1 || input.storage_paths.length > MAX_DELETE ||
      !input.storage_paths.every((path) => typeof path === "string" && pathPattern.test(path))) {
    return NextResponse.json({ error: "INVALID_CLEANUP_SELECTION" }, { status: 400 });
  }

  const paths = [...new Set(input.storage_paths as string[])];
  const { data: candidates, error: candidateError } = await supabase.rpc("admin_list_publication_attachment_orphans", {
    p_limit: MAX_SCAN,
  });
  if (candidateError || !candidates) return unavailable();

  // The Storage RLS delete policy independently repeats the 24-hour and
  // no-metadata checks, protecting against an upload completing after this scan.
  const eligible = new Set<string>(candidates.map((row: { storage_path: string }) => row.storage_path));
  const safePaths = paths.filter((path) => eligible.has(path));
  if (!safePaths.length) {
    return NextResponse.json({ deleted: 0, skipped: paths.length }, {
      headers: { "Cache-Control": "no-store" },
    });
  }

  const { error: startAuditError } = await supabase.rpc("admin_log_publication_attachment_cleanup", {
    p_action: "PUBLICATION_ATTACHMENT_ORPHAN_CLEANUP_REQUESTED",
    p_storage_paths: safePaths,
    p_deleted_count: 0,
  });
  if (startAuditError) return unavailable();

  const { data, error } = await supabase.storage.from(BUCKET).remove(safePaths);
  if (error) return NextResponse.json({ error: "STORAGE_CLEANUP_FAILED" }, { status: 502 });

  const deletedPaths = (data ?? []).map((item) => item.name).filter(Boolean);
  const { error: auditError } = await supabase.rpc("admin_log_publication_attachment_cleanup", {
    p_action: "PUBLICATION_ATTACHMENT_ORPHANS_REMOVED",
    p_storage_paths: deletedPaths,
    p_deleted_count: deletedPaths.length,
  });
  if (auditError) {
    return NextResponse.json({ error: "CLEANUP_COMPLETED_AUDIT_FAILED", deleted: deletedPaths.length }, {
      status: 502,
      headers: { "Cache-Control": "no-store" },
    });
  }

  return NextResponse.json({
    deleted: deletedPaths.length,
    skipped: paths.length - deletedPaths.length,
  }, { headers: { "Cache-Control": "no-store" } });
}
