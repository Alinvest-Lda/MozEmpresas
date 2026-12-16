-- Disposable fixture for real Supabase Auth + Storage HTTP integration.
-- The local Supabase stack supplies auth/storage schemas and their native functions.
create table public.listings (
  id uuid primary key,
  owner_id uuid not null,
  business_id uuid,
  status text not null
);
create table public.listing_attachments (
  listing_id uuid not null,
  storage_path text primary key
);
create table public.business_members (
  business_id uuid not null,
  user_id uuid not null,
  role text not null,
  primary key (business_id, user_id)
);
create table public.platform_members (
  user_id uuid primary key,
  active boolean not null,
  role text not null
);
create table public.opportunities (
  id uuid primary key,
  owner_id uuid not null,
  partner_account_id uuid,
  status text not null
);
create table public.publication_attachments (
  resource_id uuid not null,
  resource_type text not null,
  storage_path text primary key,
  file_name text not null,
  mime_type text not null,
  size_bytes bigint not null,
  kind text not null
);

create or replace function public.current_partner_account_id()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.partner_account_id', true), '')::uuid $$;
create or replace function public.current_partner_opportunity_role()
returns text language sql stable
as $$ select nullif(current_setting('request.jwt.claim.partner_opportunity_role', true), '') $$;
create or replace function public.is_super_admin()
returns boolean language sql stable security definer
set search_path = pg_catalog, public, auth, pg_temp
as $$
  select exists (
    select 1 from public.platform_members pm
    where pm.user_id = auth.uid() and pm.active and pm.role = 'super_admin'
  )
$$;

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

create policy "ci http business members self read" on public.business_members
  for select to authenticated using (user_id = (select auth.uid()));
create policy "ci http owner listing read" on public.listings
  for select to authenticated using (owner_id = (select auth.uid()));
create policy "ci http owner opportunity read" on public.opportunities
  for select to authenticated using (owner_id = (select auth.uid()));
create policy "ci http owner listing metadata read" on public.listing_attachments
  for select to authenticated using (exists (
    select 1 from public.listings l where l.id = listing_id and l.owner_id = (select auth.uid())
  ));
create policy "ci http owner listing metadata insert" on public.listing_attachments
  for insert to authenticated with check (exists (
    select 1 from public.listings l where l.id = listing_id and l.owner_id = (select auth.uid())
  ));
create policy "ci http owner listing metadata delete" on public.listing_attachments
  for delete to authenticated using (exists (
    select 1 from public.listings l where l.id = listing_id and l.owner_id = (select auth.uid())
  ));
create policy "ci http owner publication metadata read" on public.publication_attachments
  for select to authenticated using (exists (
    select 1 from public.opportunities o where o.id = resource_id and o.owner_id = (select auth.uid())
  ));
create policy "ci http owner publication metadata insert" on public.publication_attachments
  for insert to authenticated with check (resource_type = 'OPPORTUNITY' and exists (
    select 1 from public.opportunities o where o.id = resource_id and o.owner_id = (select auth.uid())
  ));
create policy "ci http owner publication metadata delete" on public.publication_attachments
  for delete to authenticated using (exists (
    select 1 from public.opportunities o where o.id = resource_id and o.owner_id = (select auth.uid())
  ));

grant insert, delete on storage.objects to authenticated;
create policy "ci http listing media owner upload" on storage.objects
  for insert to authenticated with check (
    bucket_id = 'listing-media' and (storage.foldername(name))[1] = (select auth.uid())::text
  );
create policy "ci http listing media owner delete" on storage.objects
  for delete to authenticated using (
    bucket_id = 'listing-media' and (storage.foldername(name))[1] = (select auth.uid())::text
  );
create policy "ci http publication media owner upload" on storage.objects
  for insert to authenticated with check (
    bucket_id = 'publication-media' and (storage.foldername(name))[1] = (select auth.uid())::text
  );
create policy "ci http publication media owner delete" on storage.objects
  for delete to authenticated using (
    bucket_id = 'publication-media' and (storage.foldername(name))[1] = (select auth.uid())::text
  );
