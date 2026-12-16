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
