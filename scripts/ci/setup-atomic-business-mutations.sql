create schema if not exists auth;
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if;
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role; end if;
end
$roles$;
create table auth.users (id uuid primary key);
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
create table public.businesses (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id),
  name text not null,
  slug text not null unique,
  description text,
  category_id uuid,
  location text,
  phone text,
  email text,
  website text,
  logo_url text,
  cover_url text,
  is_public boolean not null default true,
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table public.business_members (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  user_id uuid not null references auth.users(id),
  role text not null,
  created_at timestamptz not null default now(),
  unique (business_id,user_id),
  check (role in ('owner','admin','operator','member','viewer'))
);
create table public.business_portfolio_media (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  image_url text not null check (image_url <> 'https://fail.example'),
  title text,
  sort_order integer not null,
  created_at timestamptz not null default now()
);
insert into auth.users(id) values
('10000000-0000-4000-8000-000000000001'),
('10000000-0000-4000-8000-000000000002');
grant usage on schema public, auth to authenticated;
grant select, insert, update, delete on public.businesses, public.business_members, public.business_portfolio_media to authenticated;
grant execute on function auth.uid() to authenticated;
