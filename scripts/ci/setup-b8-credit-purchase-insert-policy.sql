\set ON_ERROR_STOP on
do $$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $$;
create schema if not exists auth;
create or replace function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;

create schema if not exists storage;
create table storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text not null,
  name text not null,
  owner uuid
);
alter table storage.objects enable row level security;
grant usage on schema storage to authenticated;
grant select on storage.objects to authenticated;
create policy "fixture payment proof owner read" on storage.objects
for select to authenticated
using (bucket_id='payment-proofs' and owner=(select auth.uid()));

create table public.businesses (
  id uuid primary key,
  owner_id uuid not null,
  archived_at timestamptz
);
create table public.business_members (
  business_id uuid not null,
  user_id uuid not null,
  role text not null
);
create table public.credit_packages (
  id uuid primary key,
  credit_volume integer not null,
  price_mzn numeric not null,
  active boolean not null
);
create table public.credit_purchase_requests (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null,
  package_id uuid not null,
  requester_user_id uuid not null,
  status text not null,
  amount_mzn numeric not null check(amount_mzn>=0),
  credits integer not null check(credits>0),
  payment_method text not null check(payment_method in ('MPESA','BANK_TRANSFER')),
  notes text,
  proof_path text,
  payment_reference text,
  provider_transaction_id text,
  payment_confirmed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.credit_purchase_requests enable row level security;
grant insert on public.credit_purchase_requests to authenticated,service_role;
grant select on public.businesses,public.business_members,public.credit_packages to authenticated;
insert into public.businesses(id,owner_id) values
 ('50000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000001'),
 ('50000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000002'),
 ('50000000-0000-4000-8000-000000000003','00000000-0000-4000-8000-000000000003');
insert into public.business_members(business_id,user_id,role) values
 ('50000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000001','operator');
insert into public.credit_packages(id,credit_volume,price_mzn,active) values
 ('60000000-0000-4000-8000-000000000001',100,500,true),
 ('60000000-0000-4000-8000-000000000002',200,900,false);
insert into storage.objects(bucket_id,name,owner) values
 ('payment-proofs','00000000-0000-4000-8000-000000000001/70000000-0000-4000-8000-000000000001.pdf',
  '00000000-0000-4000-8000-000000000001');
