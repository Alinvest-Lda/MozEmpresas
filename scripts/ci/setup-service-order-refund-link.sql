create schema if not exists auth;
do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;

create table public.platform_members(user_id uuid, active boolean, role text);
create table public.platform_service_orders(
  id uuid primary key, status text, payment_method text, credits_charged integer,
  business_id uuid, mpesa_reference text, amount_mzn numeric(14,2), currency text,
  renewal_status text, auto_renew boolean, updated_at timestamptz
);
create table public.business_credit_wallets(
  id uuid primary key, business_id uuid, balance_credits integer, updated_at timestamptz
);
create table public.credit_transactions(
  wallet_id uuid, type text, credits integer, amount_mzn numeric(14,2),
  reference_type text, reference_id uuid, description text
);
create table public.financial_payments(
  id uuid primary key, reference text, method text, business_id uuid,
  amount_mzn numeric(14,2), currency text, status text, provider_transaction_id text
);
create table public.platform_service_subscriptions(
  current_order_id uuid, status text, auto_renew boolean, next_renewal_at timestamptz, updated_at timestamptz
);
create table public.financial_documents(
  reference_type text, reference_id uuid, status text, metadata jsonb
);
create table public.platform_service_adjustments(
  id uuid primary key default gen_random_uuid(), order_id uuid, business_id uuid,
  adjustment_type text, amount_mzn numeric(14,2), credits integer, currency text,
  original_payment_id uuid, external_refund_reference text, reason text, actor_user_id uuid
);
create table public.partner_ad_payment_adjustments(external_refund_reference text);
create table public.partner_ad_payment_orders(external_refund_reference text);
