import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import postgres from "postgres";
import { readFile } from "node:fs/promises";
import { savePublicationAttachments } from "../lib/publications/attachments";

const enabled = Boolean(process.env.API_URL && process.env.ANON_KEY && process.env.SERVICE_ROLE_KEY && process.env.DB_URL);
const apiUrl = process.env.API_URL ?? "http://127.0.0.1:54321";
const anonKey = process.env.ANON_KEY ?? "local-anon";
const serviceKey = process.env.SERVICE_ROLE_KEY ?? "local-service-role";
const dbUrl = process.env.DB_URL ?? "postgresql://postgres:postgres@127.0.0.1:54322/postgres";
const admin = createClient(apiUrl, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
const db = postgres(dbUrl, { max: 1 });
type User = { id: string; client: SupabaseClient };

async function user(label: string): Promise<User> {
  const email = `${label}-${crypto.randomUUID()}@mozempresas.test`;
  const password = `Local-E2E-${crypto.randomUUID()}-Aa9!`;
  const created = await admin.auth.admin.createUser({ email, password, email_confirm: true });
  if (created.error || !created.data.user) throw created.error ?? new Error("Auth fixture creation failed");
  const client = createClient(apiUrl, anonKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const signed = await client.auth.signInWithPassword({ email, password });
  if (signed.error) throw signed.error;
  return { id: created.data.user.id, client };
}

describe.skipIf(!enabled)("private media over Supabase HTTP", () => {
  let owner: User;
  let outsider: User;
  let listingId: string;
  let opportunityId: string;
  let anonymous: SupabaseClient;

  beforeAll(async () => {
    owner = await user("owner");
    outsider = await user("outsider");
    anonymous = createClient(apiUrl, anonKey, { auth: { persistSession: false, autoRefreshToken: false } });

    const buckets = await admin.storage.listBuckets();
    if (buckets.error) throw buckets.error;
    for (const name of ["listing-media", "publication-media"]) {
      if (!buckets.data.some((bucket) => bucket.name === name)) {
        const result = await admin.storage.createBucket(name, { public: false });
        if (result.error) throw result.error;
      }
    }

    await db.unsafe(await readFile("scripts/ci/setup-private-media-http.sql", "utf8"));
    await db.unsafe(await readFile("supabase/migrations/20261216154657_b8_private_publication_and_listing_media.sql", "utf8"));
    await db.unsafe(await readFile("supabase/migrations/20261216180600_b8_admin_private_media_visibility.sql", "utf8"));
    await db.unsafe(await readFile("supabase/migrations/20261216181500_b8_owner_scoped_private_media_cleanup.sql", "utf8"));
    listingId = crypto.randomUUID();
    opportunityId = crypto.randomUUID();
    await db`insert into public.listings (id, owner_id, business_id, status) values (${listingId}, ${owner.id}, null, 'DRAFT')`;
    await db`insert into public.opportunities (id, owner_id, partner_account_id, status) values (${opportunityId}, ${owner.id}, null, 'DRAFT')`;
  }, 120_000);

  afterAll(async () => {
    if (owner?.id) await admin.auth.admin.deleteUser(owner.id);
    if (outsider?.id) await admin.auth.admin.deleteUser(outsider.id);
    await db.end();
  });

  it("rejects anonymous and cross-tenant uploads", async () => {
    const path = `${owner.id}/opportunity/blocked.pdf`;
    expect((await anonymous.storage.from("listing-media").upload(path, new Blob(["x"]))).error).toBeTruthy();
    expect((await anonymous.storage.from("publication-media").upload(path, new Blob(["x"]))).error).toBeTruthy();
    expect((await outsider.client.storage.from("listing-media").upload(path, new Blob(["x"]))).error).toBeTruthy();
    expect((await outsider.client.storage.from("publication-media").upload(path, new Blob(["x"]))).error).toBeTruthy();
  });

  it("executes the application upload/metadata flow, private reads, signed URL expiry and deletion", async () => {
    const pdf = new File([Uint8Array.from([37, 80, 68, 70, 45, 49, 46, 55])], "e2e.pdf", { type: "application/pdf" });
    await expect(savePublicationAttachments(owner.client, owner.id, "OPPORTUNITY", opportunityId, [pdf])).resolves.toBeUndefined();
    const rows = await db`select storage_path from public.publication_attachments where resource_id = ${opportunityId}`;
    expect(rows).toHaveLength(1);
    const path = String(rows[0].storage_path);
    expect((await owner.client.storage.from("publication-media").download(path)).error).toBeNull();
    expect((await outsider.client.storage.from("publication-media").download(path)).error).toBeTruthy();

    const signed = await owner.client.storage.from("publication-media").createSignedUrl(path, 2);
    expect(signed.error).toBeNull();
    expect((await fetch(signed.data!.signedUrl)).ok).toBe(true);
    await new Promise((resolve) => setTimeout(resolve, 2500));
    expect((await fetch(signed.data!.signedUrl)).ok).toBe(false);
    expect((await outsider.client.storage.from("publication-media").createSignedUrl(path, 60)).error).toBeTruthy();

    await outsider.client.storage.from("publication-media").remove([path]);
    expect((await owner.client.storage.from("publication-media").download(path)).error).toBeNull();
    expect((await owner.client.storage.from("publication-media").remove([path])).error).toBeNull();
    expect((await admin.storage.from("publication-media").download(path)).error).toBeTruthy();
  }, 30_000);

  it("compensates an uploaded object when metadata insertion is denied", async () => {
    const pdf = new File([Uint8Array.from([37, 80, 68, 70, 45, 49, 46, 55])], "compensate.pdf", { type: "application/pdf" });
    await expect(savePublicationAttachments(outsider.client, outsider.id, "OPPORTUNITY", opportunityId, [pdf])).rejects.toBeTruthy();
    const leftovers = await admin.storage.from("publication-media").list(`${outsider.id}/opportunity/${opportunityId}`);
    expect(leftovers.error).toBeNull();
    expect(leftovers.data ?? []).toHaveLength(0);
  }, 30_000);

  it("enforces listing media owner-only deletion", async () => {
    const path = `${owner.id}/listing/${listingId}/listing-e2e.pdf`;
    expect((await owner.client.storage.from("listing-media").upload(path, new Blob(["listing"]))).error).toBeNull();
    await db`insert into public.listing_attachments (listing_id, storage_path) values (${listingId}, ${path})`;
    await outsider.client.storage.from("listing-media").remove([path]);
    expect((await owner.client.storage.from("listing-media").download(path)).error).toBeNull();
    expect((await owner.client.storage.from("listing-media").remove([path])).error).toBeNull();
  }, 30_000);
});
