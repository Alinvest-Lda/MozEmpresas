create schema if not exists auth;
create schema if not exists private;
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
end
$roles$;
create or replace function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
create type public.listing_status as enum ('DRAFT','PUBLISHED','PAUSED','SOLD_OUT','ARCHIVED');
create table public.businesses (
  id uuid primary key,
  owner_id uuid not null,
  archived_at timestamptz
);
create table public.business_members (
  business_id uuid not null references public.businesses(id),
  user_id uuid not null,
  role text not null,
  primary key (business_id,user_id)
);
create table public.listings (
  id uuid primary key,
  owner_id uuid not null,
  business_id uuid references public.businesses(id),
  status public.listing_status not null,
  title text not null default 'Oferta de teste',
  description text not null default 'Descrição de teste',
  type text not null default 'PRODUCT',
  category_id uuid,
  location text,
  price numeric,
  currency text not null default 'MZN',
  slug text not null default 'oferta-teste',
  updated_at timestamptz not null default now()
);
insert into public.businesses(id,owner_id,archived_at) values
 ('30000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001',null),
 ('30000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000001',now());
insert into public.business_members(business_id,user_id,role) values
 ('30000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002','admin');
insert into public.listings(id,owner_id,business_id,status) values
 ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','PUBLISHED'),
 ('10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000003','30000000-0000-4000-8000-000000000001','PUBLISHED'),
 ('10000000-0000-4000-8000-000000000003','20000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000002','PUBLISHED'),
 ('10000000-0000-4000-8000-000000000004','20000000-0000-4000-8000-000000000001',null,'DRAFT');
grant usage on schema public, auth, private to authenticated;
grant execute on function auth.uid() to authenticated;
grant select, update on public.listings, public.businesses, public.business_members to authenticated;
create or replace function private.user_managed_business_ids()
returns setof uuid language sql stable security definer set search_path=''
as $fn$
  select b.id from public.businesses b where b.owner_id=(select auth.uid())
  union
  select bm.business_id from public.business_members bm
  where bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator')
$fn$;
grant execute on function private.user_managed_business_ids() to authenticated;
alter table public.listings enable row level security;
create policy test_listing_read on public.listings for select to authenticated
  using (
    owner_id=(select auth.uid())
    or business_id in (select private.user_managed_business_ids())
  );
