-- Disposable PostgreSQL fixture for the real private-media migration.
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end;
$roles$;

create schema if not exists auth;
create schema if not exists storage;

create or replace function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;

create table storage.buckets (
  id text primary key,
  name text not null,
  public boolean not null default true
);
create table storage.objects (
  bucket_id text not null,
  name text not null,
  created_at timestamptz not null default now(),
  primary key (bucket_id, name)
);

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
  storage_path text primary key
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

insert into storage.buckets(id,name,public) values
  ('listing-media','listing-media',true),
  ('publication-media','publication-media',true);

insert into public.listings(id,owner_id,business_id,status) values
 ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001',null,'PUBLISHED'),
 ('10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000001',null,'DRAFT'),
 ('10000000-0000-4000-8000-000000000003','20000000-0000-4000-8000-000000000009','30000000-0000-4000-8000-000000000001','DRAFT'),
 ('10000000-0000-4000-8000-000000000004','20000000-0000-4000-8000-000000000009','30000000-0000-4000-8000-000000000002','DRAFT');
insert into public.business_members(business_id,user_id,role) values
 ('30000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000003','operator');
insert into public.platform_members(user_id,active,role) values
 ('20000000-0000-4000-8000-000000000005',true,'super_admin'),
 ('20000000-0000-4000-8000-000000000006',false,'super_admin');

insert into public.listing_attachments(listing_id,storage_path) values
 ('10000000-0000-4000-8000-000000000001','listing/public.pdf'),
 ('10000000-0000-4000-8000-000000000002','listing/owner-draft.pdf'),
 ('10000000-0000-4000-8000-000000000003','listing/member-draft.pdf'),
 ('10000000-0000-4000-8000-000000000004','listing/private-draft.pdf');

insert into public.opportunities(id,owner_id,partner_account_id,status) values
 ('40000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001',null,'PUBLISHED'),
 ('40000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000001',null,'DRAFT'),
 ('40000000-0000-4000-8000-000000000003','20000000-0000-4000-8000-000000000009','50000000-0000-4000-8000-000000000001','DRAFT'),
 ('40000000-0000-4000-8000-000000000004','20000000-0000-4000-8000-000000000009','50000000-0000-4000-8000-000000000002','DRAFT'),
 ('40000000-0000-4000-8000-000000000005','20000000-0000-4000-8000-000000000009',null,'DRAFT');
insert into public.publication_attachments(resource_id,resource_type,storage_path) values
 ('40000000-0000-4000-8000-000000000001','OPPORTUNITY','publication/public.pdf'),
 ('40000000-0000-4000-8000-000000000002','OPPORTUNITY','publication/owner-draft.pdf'),
 ('40000000-0000-4000-8000-000000000003','OPPORTUNITY','publication/partner-draft.pdf'),
 ('40000000-0000-4000-8000-000000000004','OPPORTUNITY','publication/other-partner-draft.pdf'),
 ('40000000-0000-4000-8000-000000000005','OPPORTUNITY','publication/private-draft.pdf');

insert into storage.objects(bucket_id,name) values
 ('listing-media','listing/public.pdf'),
 ('listing-media','listing/owner-draft.pdf'),
 ('listing-media','listing/member-draft.pdf'),
 ('listing-media','listing/private-draft.pdf'),
 ('publication-media','publication/public.pdf'),
 ('publication-media','publication/owner-draft.pdf'),
 ('publication-media','publication/partner-draft.pdf'),
 ('publication-media','publication/other-partner-draft.pdf'),
 ('publication-media','publication/private-draft.pdf');

alter table storage.objects enable row level security;
grant usage on schema auth, storage, public to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;
grant execute on function public.current_partner_account_id() to anon, authenticated;
grant execute on function public.current_partner_opportunity_role() to anon, authenticated;
grant execute on function public.is_super_admin() to anon, authenticated;
grant select on storage.objects, public.listings, public.listing_attachments,
  public.business_members, public.platform_members, public.opportunities,
  public.publication_attachments to anon, authenticated;


-- Reproduce the relevant production metadata RLS boundaries. These policies
-- mirror the effective policies installed by the listing/opportunity migrations.
alter table public.listings enable row level security;
alter table public.business_members enable row level security;
alter table public.opportunities enable row level security;
alter table public.listing_attachments enable row level security;
alter table public.publication_attachments enable row level security;

create policy "ci business members self read"
  on public.business_members for select to authenticated
  using (user_id = (select auth.uid()));

create policy "ci published listings readable"
  on public.listings for select to anon, authenticated
  using (
    (status = 'PUBLISHED' and business_id is null)
    or owner_id = (select auth.uid())
    or exists (
      select 1 from public.business_members bm
      where bm.business_id = listings.business_id
        and bm.user_id = (select auth.uid())
        and bm.role in ('owner','admin','operator')
    )
  );

create policy "ci published opportunities anon read"
  on public.opportunities for select to anon
  using (status = 'PUBLISHED');

create policy "ci authenticated opportunity visibility"
  on public.opportunities for select to authenticated
  using (
    status = 'PUBLISHED'
    or owner_id = (select auth.uid())
    or (
      partner_account_id = (select public.current_partner_account_id())
      and (select public.current_partner_opportunity_role()) is not null
    )
  );

create policy "ci listing attachments published public read"
  on public.listing_attachments for select to anon, authenticated
  using (
    exists (
      select 1 from public.listings l
      where l.id = listing_attachments.listing_id
        and l.status = 'PUBLISHED'
    )
  );

create policy "ci listing attachments owner manager private read"
  on public.listing_attachments for select to authenticated
  using (
    exists (
      select 1 from public.listings l
      where l.id = listing_attachments.listing_id
        and (
          l.owner_id = (select auth.uid())
          or exists (
            select 1 from public.business_members bm
            where bm.business_id = l.business_id
              and bm.user_id = (select auth.uid())
              and bm.role in ('owner','admin','operator')
          )
        )
    )
  );

create policy "ci publication attachments published public read"
  on public.publication_attachments for select to anon, authenticated
  using (
    resource_type = 'OPPORTUNITY'
    and exists (
      select 1 from public.opportunities o
      where o.id = publication_attachments.resource_id
        and o.status = 'PUBLISHED'
    )
  );

create policy "ci publication attachments owner partner admin read"
  on public.publication_attachments for select to authenticated
  using (
    resource_type = 'OPPORTUNITY'
    and exists (
      select 1 from public.opportunities o
      where o.id = publication_attachments.resource_id
        and (
          o.owner_id = (select auth.uid())
          or (
            o.partner_account_id = (select public.current_partner_account_id())
            and (select public.current_partner_opportunity_role()) is not null
          )
          or (select public.is_super_admin())
        )
    )
  );

grant select on public.listings, public.business_members, public.opportunities,
  public.listing_attachments, public.publication_attachments to anon, authenticated;


-- Mirror the production owner-folder upload/delete policies for both buckets.
create or replace function storage.foldername(name text)
returns text[] language sql immutable strict
as $$
  select (string_to_array(name, '/'))[1:greatest(array_length(string_to_array(name, '/'), 1) - 1, 0)]
$$;

create policy "listing media owners can upload"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'listing-media'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy "listing media owners can delete"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'listing-media'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy "publication media owners can upload"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'publication-media'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy "publication media owners can delete"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'publication-media'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

grant insert, delete on storage.objects to authenticated;


-- Existing production platform-staff/admin parent-record visibility.
create policy "ci active super admins read listings"
  on public.listings for select to authenticated
  using ((select public.is_super_admin()));

create policy "ci active super admins read opportunities"
  on public.opportunities for select to authenticated
  using ((select public.is_super_admin()));


-- Mirror the production metadata write boundaries used by the application.
create policy "ci listing attachments owner manager insert"
  on public.listing_attachments for insert to authenticated
  with check (
    exists (
      select 1 from public.listings l
      where l.id = listing_attachments.listing_id
        and (
          l.owner_id = (select auth.uid())
          or exists (
            select 1 from public.business_members bm
            where bm.business_id = l.business_id
              and bm.user_id = (select auth.uid())
              and bm.role in ('owner','admin','operator')
          )
        )
    )
  );

create policy "ci listing attachments owner manager delete"
  on public.listing_attachments for delete to authenticated
  using (
    exists (
      select 1 from public.listings l
      where l.id = listing_attachments.listing_id
        and (
          l.owner_id = (select auth.uid())
          or exists (
            select 1 from public.business_members bm
            where bm.business_id = l.business_id
              and bm.user_id = (select auth.uid())
              and bm.role in ('owner','admin','operator')
          )
        )
    )
  );

create policy "ci publication attachments owner insert"
  on public.publication_attachments for insert to authenticated
  with check (
    resource_type = 'OPPORTUNITY'
    and exists (
      select 1 from public.opportunities o
      where o.id = publication_attachments.resource_id
        and o.owner_id = (select auth.uid())
    )
  );

create policy "ci publication attachments owner delete"
  on public.publication_attachments for delete to authenticated
  using (
    resource_type = 'OPPORTUNITY'
    and exists (
      select 1 from public.opportunities o
      where o.id = publication_attachments.resource_id
        and o.owner_id = (select auth.uid())
    )
  );

grant insert, delete on public.listing_attachments, public.publication_attachments to authenticated;
