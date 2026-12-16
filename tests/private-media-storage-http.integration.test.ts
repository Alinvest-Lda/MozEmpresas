import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import postgres from "postgres";
import { savePublicationAttachments } from "../lib/publications/attachments";

const apiUrl = process.env.API_URL;
const anonKey = process.env.ANON_KEY;
const serviceRoleKey = process.env.SERVICE_ROLE_KEY;
const databaseUrl = process.env.DB_URL;

if (!apiUrl || !anonKey || !serviceRoleKey || !databaseUrl) {
  throw new Error("Supabase local-stack environment is incomplete (API_URL, ANON_KEY, SERVICE_ROLE_KEY, DB_URL).");
}

const admin = createClient(apiUrl, serviceRoleKey, { auth: { persistSession: false, autoRefreshToken: false } });
const db = postgres(databaseUrl, { max: 1 });

type TestUser = { id: string; client: SupabaseClient };

async function createUser(label: string): Promise<TestUser> {
  const email = `${label}-${crypto.randomUUID()}@mozempresas.test`;
  const password = `Local-E2E-${crypto.randomUUID()}-Aa9!`;
  const created = await admin.auth.admin.createUser({ email, password, email_confirm: true });
  if (created.error || !created.data.user) throw created.error ?? new Error("Local test user was not created.");
  const client = createClient(apiUrl!, anonKey!, { auth: { persistSession: false, autoRefreshToken: false } });
  const signedIn = await client.auth.signInWithPassword({ email, password });
  if (signedIn.error || !signedIn.data.user) throw signedIn.error ?? new Error("Local test user sign-in failed.");
  return { id: created.data.user.id, client };
}

async function installFixtures(ownerId: string) {
  await db.unsafe(`
    create table public.listings (
      id uuid primary key, owner_id uuid not null, business_id uuid, status text not null
    );
    create table public.listing_attachments (
      listing_id uuid not null, storage_path text primary key
    );
    create table public.business_members (
      business_id uuid not null, user_id uuid not null, role text not null,
      primary key (business_id, user_id)
    );
    create table public.platform_members (
      user_id uuid primary key, active boolean not null, role text not null
    );
    create table public.opportunities (
      id uuid primary key, owner_id uuid not null, partner_account_id uuid, status text not null
    );
    create table public.publication_attachments (
      resource_id uuid not null, resource_type text not null, storage_path text primary key,
      file_name text not null, mime_type text not null, size_bytes bigint not null, kind text not null
    );

    create or replace function public.current_partner_account_id()
    returns uuid language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.partner_account_id', true), '')::uuid $$;
    create or replace function public.current_partner_opportunity_role()
    returns text language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.partner_opportunity_role', true), '') $$;
    create or replace function public.is_super_admin()
    returns boolean language sql stable security definer
    set search_path = pg_catalog, public, auth, pg_temp as
    $$ select exists (
      select 1 from public.platform_members pm
      where pm.user_id = auth.uid() and pm.active and pm.role = 'super_admin'
    ) $$;

    alter table public.listings enable row level security;
    alter table public.listing_attachments enable row level security;
    alter table public.business_members enable row level security;
    alter table public.opportunities enable row level security;
    alter table public.publication_attachments enable row level security;

    grant usage on schema public to anon, authenticated;
    grant select on public.listings, public.opportunities, public.business_members,
      public.platform_members, public.listing_attachments, public.publication_attachments
      to anon, authenticated;
    grant insert, delete on public.listing_attachments, public.publication_attachments to authenticated;
    grant insert, delete on storage.objects to authenticated;

    create policy "ci http owner listing read" on public.listings for select to authenticated
      using (owner_id = (select auth.uid()));
    create policy "ci http owner opportunity read" on public.opportunities for select to authenticated
      using (owner_id = (select auth.uid()));
    create policy "ci http owner listing metadata read" on public.listing_attachments for select to authenticated
      using (exists (select 1 from public.listings l where l.id = listing_id and l.owner_id = (select auth.uid())));
    create policy "ci http owner listing metadata insert" on public.listing_attachments for insert to authenticated
      with check (exists (select 1 from public.listings l where l.id = listing_id and l.owner_id = (select auth.uid())));
    create policy "ci http owner listing metadata delete" on public.listing_attachments for delete to authenticated
      using (exists (select 1 from public.listings l where l.id = listing_id and l.owner_id = (select auth.uid())));
    create policy "ci http owner publication metadata read" on public.publication_attachments for select to authenticated
      using (exists (select 1 from public.opportunities o where o.id = resource_id and o.owner_id = (select auth.uid())));
    create policy "ci http owner publication metadata insert" on public.publication_attachments for insert to authenticated
      with check (resource_type = 'OPPORTUNITY' and exists (
        select 1 from public.opportunities o where o.id = resource_id and o.owner_id = (select auth.uid())
      ));
    create policy "ci http owner publication metadata delete" on public.publication_attachments for delete to authenticated
      using (exists (select 1 from public.opportunities o where o.id = resource_id and o.owner_id = (select auth.uid())));

    create policy "ci http listing media owner upload" on storage.objects for insert to authenticated
      with check (bucket_id = 'listing-media' and (storage.foldername(name))[1] = (select auth.uid())::text);
    create policy "ci http listing media owner delete" on storage.objects for delete to authenticated
      using (bucket_id = 'listing-media' and (storage.foldername(name))[1] = (select auth.uid())::text);
    create policy "ci http publication media owner upload" on storage.objects for insert to authenticated
      with check (bucket_id = 'publication-media' and (storage.foldername(name))[1] = (select auth.uid())::text);
    create policy "ci http publication media owner delete" on storage.objects for delete to authenticated
      using (bucket_id = 'publication-media' and (storage.foldername(name))[1] = (select auth.uid())::text);
  `);

  const listingId = crypto.randomUUID();
  const opportunityId = crypto.randomUUID();
  await db`
    insert into public.listings (id, owner_id, business_id, status)
    values (${listingId}, ${ownerId}, null, 'DRAFT')
  `;
  await db`
    insert into public.opportunities (id, owner_id, partner_account_id, status)
    values (${opportunityId}, ${ownerId}, null, 'DRAFT')
  `;
  return { listingId, opportunityId };
}

describe("private media through the real Supabase Storage HTTP API", () => {
  let owner: TestUser;
  let outsider: TestUser;
  let anonymous: SupabaseClient;
  let listingId: string;
  let opportunityId: string;

  beforeAll(async () => {
    owner = await createUser("owner");
    outsider = await createUser("outsider");
    anonymous = createClient(apiUrl!, anonKey!, { auth: { persistSession: false, autoRefreshToken: false } });

    for (const bucket of ["listing-media", "publication-media"]) {
      const created = await admin.storage.createBucket(bucket, { public: false });
      if (created.error) throw created.error;
    }

    ({ listingId, opportunityId } = await installFixtures(owner.id));
    const migration = await import("node:fs/promises").then(fs =>
      fs.readFile("supabase/migrations/20261216154657_b8_private_publication_and_listing_media.sql", "utf8")
    );
    await db.unsafe(migration);
  }, 120_000);

  afterAll(async () => {
    await owner?.client.auth.signOut();
    await outsider?.client.auth.signOut();
    await admin.auth.admin.deleteUser(owner?.id ?? "");
    await admin.auth.admin.deleteUser(outsider?.id ?? "");
    await db.end();
  });

  it("denies anonymous and cross-tenant uploads to both private buckets", async () => {
    const path = `${owner.id}/e2e/denied.pdf`;
    const anonymousUpload = await anonymous.storage.from("listing-media").upload(path, new Blob(["private"]));
    expect(anonymousUpload.error).toBeTruthy();

    const outsiderListing = await outsider.client.storage.from("listing-media").upload(path, new Blob(["private"]));
    expect(outsiderListing.error).toBeTruthy();
    const outsiderPublication = await outsider.client.storage.from("publication-media").upload(path, new Blob(["private"]));
    expect(outsiderPublication.error).toBeTruthy();
  });

  it("runs the application upload-plus-metadata flow and enforces owner-only reads", async () => {
    const pdf = new File([Uint8Array.from([0x25, 0x50, 0x44, 0x46, 0x2d, 0x31, 0x2e, 0x37])], "e2e.pdf", { type: "application/pdf" });
    await expect(savePublicationAttachments(owner.client, owner.id, "OPPORTUNITY", opportunityId, [pdf])).resolves.toBeUndefined();

    const rows = await db`select storage_path from public.publication_attachments where resource_id = ${opportunityId}`;
    expect(rows).toHaveLength(1);
    const path = String(rows[0].storage_path);

    const ownerDownload = await owner.client.storage.from("publication-media").download(path);
    expect(ownerDownload.error).toBeNull();
    expect(ownerDownload.data).not.toBeNull();

    const outsiderDownload = await outsider.client.storage.from("publication-media").download(path);
    expect(outsiderDownload.error).toBeTruthy();

    const signed = await owner.client.storage.from("publication-media").createSignedUrl(path, 2);
    expect(signed.error).toBeNull();
    expect(signed.data?.signedUrl).toBeTruthy();
    const signedResponse = await fetch(signed.data!.signedUrl);
    expect(signedResponse.ok).toBe(true);
    expect(await signedResponse.arrayBuffer()).toBeTruthy();

    await new Promise(resolve => setTimeout(resolve, 2300));
    const expiredResponse = await fetch(signed.data!.signedUrl);
    expect(expiredResponse.ok).toBe(false);

    const outsiderSigned = await outsider.client.storage.from("publication-media").createSignedUrl(path, 60);
    expect(outsiderSigned.error).toBeTruthy();

    const outsiderDelete = await outsider.client.storage.from("publication-media").remove([path]);
    expect(outsiderDelete.error).toBeNull();
    const stillPresent = await owner.client.storage.from("publication-media").download(path);
    expect(stillPresent.error).toBeNull();

    const ownerDelete = await owner.client.storage.from("publication-media").remove([path]);
    expect(ownerDelete.error).toBeNull();
    const deleted = await admin.storage.from("publication-media").download(path);
    expect(deleted.error).toBeTruthy();
  }, 30_000);

  it("compensates a successful upload when metadata insertion is denied", async () => {
    const pdf = new File([Uint8Array.from([0x25, 0x50, 0x44, 0x46, 0x2d, 0x31, 0x2e, 0x37])], "compensate.pdf", { type: "application/pdf" });
    await expect(savePublicationAttachments(outsider.client, outsider.id, "OPPORTUNITY", opportunityId, [pdf])).rejects.toBeTruthy();

    const leftovers = await admin.storage.from("publication-media").list(`${outsider.id}/opportunity/${opportunityId}`);
    expect(leftovers.error).toBeNull();
    expect(leftovers.data ?? []).toHaveLength(0);
  }, 30_000);

  it("accepts owner uploads and rejects outsider deletion in listing media", async () => {
    const path = `${owner.id}/${listingId}/listing-e2e.pdf`;
    const uploaded = await owner.client.storage.from("listing-media").upload(path, new Blob(["listing media"]));
    expect(uploaded.error).toBeNull();

    await db`insert into public.listing_attachments (listing_id, storage_path) values (${listingId}, ${path})`;
    const outsiderDelete = await outsider.client.storage.from("listing-media").remove([path]);
    expect(outsiderDelete.error).toBeNull();

    const ownerDownload = await owner.client.storage.from("listing-media").download(path);
    expect(ownerDownload.error).toBeNull();

    const ownerDelete = await owner.client.storage.from("listing-media").remove([path]);
    expect(ownerDelete.error).toBeNull();
  }, 30_000);
});
