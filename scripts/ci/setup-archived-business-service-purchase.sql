-- Isolated fixture for archived-business service purchase authorization.
create schema if not exists auth;
do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;

create or replace function auth.uid()
returns uuid language sql stable
as $function$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$function$;

create table public.businesses(
  id uuid primary key,
  owner_id uuid not null,
  archived_at timestamptz
);
create table public.business_members(
  business_id uuid not null,
  user_id uuid not null,
  role text not null
);
create table public.platform_services(
  id uuid primary key,
  name text not null,
  active boolean not null,
  price numeric(14,2),
  currency text,
  renewal_period text,
  billing text,
  default_term_days integer
);
create table public.platform_service_orders(
  id uuid primary key default gen_random_uuid(),
  service_id uuid,
  business_id uuid,
  requester_user_id uuid,
  amount_mzn numeric(14,2),
  currency text,
  payment_method text,
  credits_charged integer,
  status text,
  mpesa_reference text,
  starts_at timestamptz,
  ends_at timestamptz,
  renewal_period text,
  auto_renew boolean,
  renewal_status text,
  mpesa_idempotency_key uuid,
  idempotency_key uuid
);
create table public.financial_payments(
  id uuid primary key default gen_random_uuid(),
  business_id uuid,
  user_id uuid,
  amount_mzn numeric(14,2),
  currency text,
  method text,
  status text,
  reference text
);
create table public.business_credit_wallets(
  id uuid primary key default gen_random_uuid(),
  business_id uuid,
  balance_credits integer,
  updated_at timestamptz
);
create table public.platform_service_subscriptions(
  id uuid primary key default gen_random_uuid(),
  service_id uuid,
  business_id uuid,
  current_order_id uuid,
  status text,
  starts_at timestamptz,
  ends_at timestamptz,
  renewal_period text,
  auto_renew boolean,
  next_renewal_at timestamptz
);
create table public.credit_transactions(
  id uuid primary key default gen_random_uuid(),
  wallet_id uuid,
  type text,
  credits integer,
  amount_mzn numeric(14,2),
  reference_type text,
  reference_id uuid,
  description text
);
create table public.financial_documents(
  id uuid primary key default gen_random_uuid(),
  business_id uuid,
  user_id uuid,
  document_type text,
  document_number text,
  status text,
  amount_mzn numeric(14,2),
  currency text,
  reference_type text,
  reference_id uuid,
  due_at timestamptz,
  metadata jsonb
);

-- Fixture rows are seeded under the authenticated role to exercise RPC authorization.
grant all privileges on all tables in schema public to authenticated;
