import { NextResponse } from "next/server";
import { getSuperAdminContext } from "@/lib/auth/super-admin";
import { createAdminClient, enforceRateLimit, getPostgresClient, rateLimitResponse } from "@/lib/security/rate-limit";

export const dynamic = "force-dynamic";

const BUCKET = "publication-media";
const MINIMUM_ORPHAN_AGE_HOURS = 24;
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

export async function GET(request: Request) {
  const { authorized } = await getSuperAdminContext();
  if (!authorized) return NextResponse.json({ error: "SUPER_ADMIN_REQUIRED" }, { status: 403 });

  const rate = await enforceRateLimit(request, {
    limit: 20,
    windowSeconds: 60,
    scope: "admin-publication-orphan-scan",
  });
  if (!rate.allowed) return rateLimitResponse(rate.unavailable);

  const sql = getPostgresClient();
  if (!sql) return unavailable();

  try {
    const rows = await sql.unsafe(
      `select o.name as storage_path, o.created_at, o.metadata
       from storage.objects o
       where o.bucket_id = $1
         and o.created_at < now() - ($2 * interval '1 hour')
         and not exists (
           select 1 from public.publication_attachments a
           where a.storage_path = o.name
         )
       order by o.created_at asc
       limit $3`,
      [BUCKET, MINIMUM_ORPHAN_AGE_HOURS, MAX_SCAN + 1],
    );
    return NextResponse.json({
      candidates: rows.slice(0, MAX_SCAN).map((row) => ({
        storage_path: row.storage_path,
        created_at: row.created_at,
        size_bytes: Number(row.metadata?.size ?? 0) || null,
      })),
      has_more: rows.length > MAX_SCAN,
      minimum_age_hours: MINIMUM_ORPHAN_AGE_HOURS,
    }, { headers: { "Cache-Control": "no-store" } });
  } catch {
    return unavailable();
  }
}

export async function POST(request: Request) {
  const { authorized, user } = await getSuperAdminContext();
  if (!authorized || !user) return NextResponse.json({ error: "SUPER_ADMIN_REQUIRED" }, { status: 403 });

  const rate = await enforceRateLimit(request, {
    limit: 5,
    windowSeconds: 60,
    scope: "admin-publication-orphan-cleanup",
  });
  if (!rate.allowed) return rateLimitResponse(rate.unavailable);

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
  const sql = getPostgresClient();
  const admin = createAdminClient();
  if (!sql || !admin) return unavailable();

  try {
    // Re-check age and metadata immediately before deletion. The 24-hour grace
    // period protects objects uploaded while their publication row is pending.
    const candidates = await sql.unsafe(
      `select o.name as storage_path
       from storage.objects o
       where o.bucket_id = $1
         and o.name = any($2::text[])
         and o.created_at < now() - ($3 * interval '1 hour')
         and not exists (
           select 1 from public.publication_attachments a
           where a.storage_path = o.name
         )`,
      [BUCKET, paths, MINIMUM_ORPHAN_AGE_HOURS],
    );
    const safePaths = candidates.map((row) => row.storage_path as string);
    if (!safePaths.length) {
      return NextResponse.json({ deleted: 0, skipped: paths.length }, {
        headers: { "Cache-Control": "no-store" },
      });
    }

    const { error: startAuditError } = await admin.from("audit_logs").insert({
      actor_id: user.id,
      action: "PUBLICATION_ATTACHMENT_ORPHAN_CLEANUP_REQUESTED",
      resource_type: "STORAGE_BUCKET",
      before_data: { bucket: BUCKET, candidate_count: safePaths.length, storage_paths: safePaths },
    });
    if (startAuditError) return unavailable();

    const { data, error } = await admin.storage.from(BUCKET).remove(safePaths);
    if (error) return NextResponse.json({ error: "STORAGE_CLEANUP_FAILED" }, { status: 502 });

    const deletedPaths = (data ?? []).map((item) => item.name).filter(Boolean);
    const { error: auditError } = await admin.from("audit_logs").insert({
      actor_id: user.id,
      action: "PUBLICATION_ATTACHMENT_ORPHANS_REMOVED",
      resource_type: "STORAGE_BUCKET",
      before_data: { bucket: BUCKET, candidate_count: safePaths.length },
      after_data: { deleted_count: deletedPaths.length, storage_paths: deletedPaths },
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
  } catch {
    return unavailable();
  }
}
