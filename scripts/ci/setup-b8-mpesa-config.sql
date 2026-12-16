-- Isolated fixture for B8 M-Pesa configuration migrations.
do $roles$ begin create role anon nologin; exception when duplicate_object then null; end $roles$;
do $roles$ begin create role authenticated nologin; exception when duplicate_object then null; end $roles$;
do $roles$ begin create role service_role nologin bypassrls; exception when duplicate_object then null; end $roles$;

create schema if not exists auth;
create schema if not exists private;
create schema if not exists vault;

create table public.platform_members (
  user_id uuid not null,
  role text not null,
  active boolean not null default true
);

create table private.mpesa_gateway_config (
  singleton boolean primary key default true,
  environment text not null default 'sandbox',
  api_base_url text not null default 'http://api.sandbox.vm.co.mz',
  c2b_port integer not null default 18352,
  status_port integer not null default 18353,
  c2b_path text not null default '/ipg/v1x/c2bPayment/singleStage/',
  status_path text not null default '/ipg/v1x/queryTransactionStatus/',
  origin text not null default 'developer.mpesa.vm.co.mz',
  service_provider_code text not null default '000000',
  response_url text,
  timeout_ms integer not null default 15000,
  sandbox_test_enabled boolean not null default false,
  sandbox_test_msisdn text,
  sandbox_test_amount numeric not null default 10,
  api_key_secret_id uuid,
  public_key_secret_id uuid,
  configured boolean not null default false,
  updated_by uuid,
  updated_at timestamptz not null default now()
);

create table private.mpesa_gateway_config_audit (
  id bigint generated always as identity primary key,
  actor_user_id uuid,
  environment text not null,
  changed_fields text[] not null default '{}',
  changed_at timestamptz not null default now()
);

create or replace function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;

create or replace function vault.create_secret(text,text,text)
returns uuid language sql
as $$ select 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'::uuid $$;

create or replace function vault.update_secret(uuid,text,text,text)
returns uuid language sql
as $$ select $1 $$;

-- Simulate the legacy misspelling that the follow-up migration must repair.
create or replace function private.admin_save_mpesa_gateway_config_internal(
  p_config jsonb,p_api_key text default null,p_public_key text default null
) returns jsonb
language plpgsql security definer
set search_path=public,private,auth,vault,pg_temp
as $function$
begin
  return jsonb_build_object('secret_name','mozempesas_mpesa_public_key');
end
$function$;
