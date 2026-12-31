create extension if not exists pgcrypto;
create schema if not exists auth;
create schema if not exists private;

do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end
$roles$;

create or replace function auth.role() returns text language sql stable as $$
  select coalesce(current_setting('request.jwt.claim.role',true),'')
$$;

create table public.businesses(id uuid primary key, archived_at timestamptz);
create table public.credit_purchase_requests(
  id uuid primary key, business_id uuid not null, package_id uuid,
  amount_mzn numeric(14,2) not null, credits integer not null,
  status text not null, payment_method text, payment_reference text,
  provider_transaction_id text, mpesa_attempt_state text not null default 'NOT_STARTED',
  mpesa_msisdn text, mpesa_service_provider_code text, mpesa_initiated_at timestamptz,
  mpesa_conversation_id text, mpesa_gateway_response_code text, mpesa_gateway_response_desc text,
  payment_confirmed_at timestamptz, updated_at timestamptz not null default now()
);
create unique index credit_purchase_requests_provider_transaction_uidx
  on public.credit_purchase_requests(provider_transaction_id) where provider_transaction_id is not null;

create or replace function public.confirm_mpesa_credit_purchase(
  p_payment_reference text,p_provider_transaction_id text,p_amount_mzn numeric,
  p_currency text,p_payload jsonb default '{}'::jsonb
) returns jsonb language plpgsql security definer set search_path=public,pg_temp
as $function$
begin
  if auth.role()<>'service_role' then raise exception 'SERVICE_ROLE_REQUIRED'; end if;
  update public.credit_purchase_requests
  set status='PAID',provider_transaction_id=p_provider_transaction_id,updated_at=now()
  where payment_reference=p_payment_reference and amount_mzn=p_amount_mzn and status='PAYMENT_PENDING';
  if not found then raise exception 'CREDIT_PURCHASE_NOT_PAYABLE'; end if;
  return jsonb_build_object('already_processed',false);
end
$function$;

create function public.finish_mpesa_credit_purchase_initiation(
  uuid,text,text,text,text
) returns jsonb language sql security definer set search_path=public,pg_temp
as $$ select '{}'::jsonb $$;

create table private.mpesa_gateway_config(
  singleton boolean primary key default true check(singleton),
  environment text not null default 'sandbox',
  api_base_url text not null default 'http://api.sandbox.vm.co.mz',
  origin text not null default 'developer.mpesa.vm.co.mz',
  timeout_ms integer not null default 15000,
  service_provider_code text not null default '902809',
  sandbox_test_msisdn text,
  constraint mpesa_gateway_test_msisdn_check
    check(sandbox_test_msisdn is null or sandbox_test_msisdn ~ '^2588[2-9][0-9]{7}$')
);
insert into private.mpesa_gateway_config(singleton,environment,api_base_url,origin,timeout_ms,service_provider_code)
values(true,'sandbox','http://api.sandbox.vm.co.mz','developer.mpesa.vm.co.mz',15000,'902809');

create function public.admin_get_mpesa_gateway_config()
returns jsonb language sql
as $function$
  select jsonb_build_object('api_base_url','http://api.sandbox.vm.co.mz','origin','developer.mpesa.vm.co.mz','timeout_ms',15000,'service_provider_code','902809')
$function$;

create function public.admin_save_mpesa_gateway_config(p_config jsonb,p_api_key text,p_public_key text)
returns jsonb language plpgsql
as $function$
declare v_url text := p_config->>'api_base_url';
begin
  if v_url !~ '^https?://[^/]+$' then raise exception 'INVALID_MPESA_BASE_URL'; end if;
  if coalesce(p_config->>'sandbox_test_msisdn','') !~ '^2588[2-9][0-9]{7}$' then raise exception 'INVALID_TEST_MSISDN'; end if;
  return '{}'::jsonb;
end
$function$;

create table public.user_payment_settings(
  user_id uuid primary key,
  mpesa_msisdn text,
  constraint user_payment_settings_mpesa_msisdn_format_check
    check(mpesa_msisdn is null or mpesa_msisdn ~ '^2588[2-9][0-9]{7}$')
);
create table public.financial_payments(
  id uuid primary key, business_id uuid, user_id uuid, reference text, method text,
  status text, amount_mzn numeric(14,2), currency text,
  provider_transaction_id text, mpesa_customer_msisdn text,
  mpesa_transaction_reference text, mpesa_response_code text,
  mpesa_response_desc text, mpesa_requested_at timestamptz
);
create table public.platform_service_orders(
  id uuid primary key, business_id uuid not null, status text not null,
  renewal_status text, updated_at timestamptz not null default now()
);
create table public.mpesa_sandbox_test_runs(id uuid primary key);
