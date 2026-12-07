\set ON_ERROR_STOP on
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end
$roles$;

create schema if not exists auth;
create or replace function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;

create table public.businesses (
  id uuid primary key,
  owner_id uuid not null
);
create table public.business_members (
  business_id uuid not null,
  user_id uuid not null,
  role text not null
);
create table public.listings (
  id uuid primary key,
  owner_id uuid not null,
  business_id uuid not null,
  status text not null
);
create table public.listing_attachments (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null,
  storage_path text not null,
  file_name text not null,
  mime_type text not null,
  size_bytes bigint not null default 0,
  kind text not null,
  created_at timestamptz not null default now()
);
create table public.business_portfolio_media (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null,
  image_url text not null,
  title text,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);
create table public.commerce_orders (id uuid primary key);
create table public.business_buyer_interests (id uuid primary key);
create table public.credit_purchase_requests (id uuid primary key);
create table public.notifications (id uuid primary key);
create table public.user_payment_settings (
  user_id uuid primary key,
  mpesa_msisdn text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.listing_attachments enable row level security;
alter table public.business_portfolio_media enable row level security;
alter table public.commerce_orders enable row level security;
alter table public.business_buyer_interests enable row level security;
alter table public.credit_purchase_requests enable row level security;
alter table public.notifications enable row level security;
alter table public.user_payment_settings enable row level security;

-- Simulate the broad default grants found in the connected database.
grant select on public.businesses, public.listings to anon, authenticated;
grant select on public.business_members to authenticated;

grant all on public.listing_attachments, public.business_portfolio_media,
  public.commerce_orders, public.business_buyer_interests,
  public.credit_purchase_requests, public.notifications,
  public.user_payment_settings to anon, authenticated;
grant all on public.listing_attachments, public.business_portfolio_media,
  public.commerce_orders, public.business_buyer_interests,
  public.credit_purchase_requests, public.notifications,
  public.user_payment_settings to service_role;

insert into public.businesses(id,owner_id) values
 ('50000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000001'),
 ('50000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000002');
insert into public.listings(id,owner_id,business_id,status) values
 ('60000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000001','PUBLISHED'),
 ('60000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000001','DRAFT'),
 ('60000000-0000-4000-8000-000000000003','00000000-0000-4000-8000-000000000002','50000000-0000-4000-8000-000000000002','DRAFT');
insert into public.business_members(business_id,user_id,role) values
 ('50000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000003','operator');
insert into public.listing_attachments(id,listing_id,storage_path,file_name,mime_type,kind) values
 ('70000000-0000-4000-8000-000000000001','60000000-0000-4000-8000-000000000001','published/file.pdf','file.pdf','application/pdf','DOCUMENT'),
 ('70000000-0000-4000-8000-000000000002','60000000-0000-4000-8000-000000000002','draft/file.pdf','file.pdf','application/pdf','DOCUMENT'),
 ('70000000-0000-4000-8000-000000000003','60000000-0000-4000-8000-000000000003','other/file.pdf','file.pdf','application/pdf','DOCUMENT');
