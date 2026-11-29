-- Manual M-Pesa gateway configuration for Super Admin.
-- Non-secret settings live in a private schema; API credentials live in Supabase Vault.
create extension if not exists supabase_vault with schema vault;
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
grant usage on schema private to service_role;

create table if not exists private.mpesa_gateway_config (
  singleton boolean primary key default true check (singleton),
  environment text not null default 'sandbox' check (environment in ('sandbox','production')),
  api_base_url text not null default 'http://api.sandbox.vm.co.mz',
  c2b_port integer not null default 18352 check (c2b_port between 1 and 65535),
  status_port integer not null default 18353 check (status_port between 1 and 65535),
  c2b_path text not null default '/ipg/v1x/c2bPayment/singleStage/',
  status_path text not null default '/ipg/v1x/queryTransactionStatus/',
  origin text not null default 'developer.mpesa.vm.co.mz',
  service_provider_code text not null default '171717',
  response_url text,
  timeout_ms integer not null default 15000 check (timeout_ms between 3000 and 60000),
  sandbox_test_enabled boolean not null default false,
  sandbox_test_msisdn text,
  sandbox_test_amount numeric(12,2) not null default 10 check (sandbox_test_amount > 0),
  api_key_secret_id uuid,
  public_key_secret_id uuid,
  configured boolean not null default false,
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  constraint mpesa_gateway_paths_check check (
    c2b_path like '/%' and status_path like '/%'
    and length(c2b_path) <= 200 and length(status_path) <= 200
  ),
  constraint mpesa_gateway_shortcode_check check (service_provider_code ~ '^[0-9]{1,12}$'),
  constraint mpesa_gateway_test_msisdn_check check (
    sandbox_test_msisdn is null or sandbox_test_msisdn ~ '^2588[2-9][0-9]{7}$'
  )
);
alter table private.mpesa_gateway_config enable row level security;
revoke all on private.mpesa_gateway_config from public, anon, authenticated, service_role;

create table if not exists private.mpesa_gateway_config_audit (
  id bigint generated always as identity primary key,
  actor_user_id uuid references auth.users(id) on delete set null,
  environment text not null,
  changed_fields text[] not null default '{}',
  changed_at timestamptz not null default now()
);
alter table private.mpesa_gateway_config_audit enable row level security;
revoke all on private.mpesa_gateway_config_audit from public, anon, authenticated, service_role;

create or replace function public.admin_get_mpesa_gateway_config()
returns jsonb
language plpgsql
security definer
set search_path = public, private, auth, pg_temp
as $function$
declare v_user uuid := auth.uid(); v_cfg private.mpesa_gateway_config%rowtype;
begin
  if v_user is null or not exists (
    select 1 from public.platform_members
    where user_id=v_user and role='super_admin' and active=true
  ) then raise exception 'SUPER_ADMIN_REQUIRED'; end if;
  select * into v_cfg from private.mpesa_gateway_config where singleton=true;
  if not found then
    return jsonb_build_object('configured',false,'environment','sandbox',
      'api_base_url','http://api.sandbox.vm.co.mz','c2b_port',18352,'status_port',18353,
      'c2b_path','/ipg/v1x/c2bPayment/singleStage/','status_path','/ipg/v1x/queryTransactionStatus/',
      'origin','developer.mpesa.vm.co.mz','service_provider_code','171717',
      'timeout_ms',15000,'sandbox_test_enabled',false,'sandbox_test_amount',10,
      'has_api_key',false,'has_public_key',false);
  end if;
  return jsonb_build_object(
    'configured',v_cfg.configured,'environment',v_cfg.environment,'api_base_url',v_cfg.api_base_url,
    'c2b_port',v_cfg.c2b_port,'status_port',v_cfg.status_port,'c2b_path',v_cfg.c2b_path,
    'status_path',v_cfg.status_path,'origin',v_cfg.origin,'service_provider_code',v_cfg.service_provider_code,
    'response_url',v_cfg.response_url,'timeout_ms',v_cfg.timeout_ms,
    'sandbox_test_enabled',v_cfg.sandbox_test_enabled,'sandbox_test_msisdn',v_cfg.sandbox_test_msisdn,
    'sandbox_test_amount',v_cfg.sandbox_test_amount,'has_api_key',v_cfg.api_key_secret_id is not null,
    'has_public_key',v_cfg.public_key_secret_id is not null,'updated_at',v_cfg.updated_at
  );
end
$function$;

create or replace function public.admin_save_mpesa_gateway_config(
  p_config jsonb, p_api_key text default null, p_public_key text default null
) returns jsonb
language plpgsql
security definer
set search_path = public, private, auth, vault, pg_temp
as $function$
declare
  v_user uuid := auth.uid();
  v_old private.mpesa_gateway_config%rowtype;
  v_api_id uuid;
  v_public_id uuid;
  v_env text;
  v_url text;
  v_fields text[] := '{}';
begin
  if v_user is null or not exists (
    select 1 from public.platform_members
    where user_id=v_user and role='super_admin' and active=true
  ) then raise exception 'SUPER_ADMIN_REQUIRED'; end if;
  if jsonb_typeof(p_config) <> 'object' then raise exception 'INVALID_CONFIGURATION'; end if;

  v_env := coalesce(p_config->>'environment','sandbox');
  v_url := trim(coalesce(p_config->>'api_base_url',''));
  if v_env not in ('sandbox','production') then raise exception 'INVALID_MPESA_ENVIRONMENT'; end if;
  if v_url !~ '^https?://[^/]+$' then raise exception 'INVALID_MPESA_BASE_URL'; end if;
  if v_env='production' and v_url !~ '^https://' then raise exception 'PRODUCTION_REQUIRES_HTTPS'; end if;
  if v_env='sandbox' and split_part(split_part(v_url,'://',2),'/',1) <> 'api.sandbox.vm.co.mz' then
    raise exception 'SANDBOX_HOST_MISMATCH';
  end if;
  if length(coalesce(p_config->>'service_provider_code','')) not between 1 and 12
     or coalesce(p_config->>'service_provider_code','') !~ '^[0-9]+$' then raise exception 'INVALID_SHORTCODE'; end if;
  if coalesce(p_config->>'c2b_path','') !~ '^/[A-Za-z0-9/_-]+/$'
     or coalesce(p_config->>'status_path','') !~ '^/[A-Za-z0-9/_-]+/$' then raise exception 'INVALID_API_PATH'; end if;
  if coalesce(p_config->>'origin','') !~ '^[A-Za-z0-9.*_-]+$' then raise exception 'INVALID_ORIGIN'; end if;
  if coalesce((p_config->>'c2b_port')::integer,0) not between 1 and 65535
     or coalesce((p_config->>'status_port')::integer,0) not between 1 and 65535 then raise exception 'INVALID_API_PORT'; end if;
  if coalesce((p_config->>'timeout_ms')::integer,15000) not between 3000 and 60000 then raise exception 'INVALID_TIMEOUT'; end if;
  if nullif(p_config->>'response_url','') is not null
     and (p_config->>'response_url') !~ '^https://' then raise exception 'RESPONSE_URL_REQUIRES_HTTPS'; end if;
  if nullif(p_config->>'sandbox_test_msisdn','') is not null
     and (p_config->>'sandbox_test_msisdn') !~ '^2588[2-9][0-9]{7}$' then raise exception 'INVALID_TEST_MSISDN'; end if;
  if p_api_key is not null and p_api_key <> '' and length(p_api_key) <> 32 then raise exception 'INVALID_MPESA_API_KEY_LENGTH'; end if;
  if p_public_key is not null and p_public_key <> '' and length(regexp_replace(p_public_key,'\\s','','g')) < 100 then raise exception 'INVALID_MPESA_PUBLIC_KEY'; end if;

  select * into v_old from private.mpesa_gateway_config where singleton=true for update;
  v_api_id := v_old.api_key_secret_id;
  v_public_id := v_old.public_key_secret_id;
  if p_api_key is not null and p_api_key <> '' then
    if v_api_id is null then
      v_api_id := vault.create_secret(p_api_key,'mozempresas_mpesa_api_key','M-Pesa API Key; secret, never return to clients');
    else
      perform vault.update_secret(v_api_id,p_api_key,'mozempresas_mpesa_api_key','M-Pesa API Key; secret, never return to clients');
    end if;
    v_fields := array_append(v_fields,'api_key');
  end if;
  if p_public_key is not null and p_public_key <> '' then
    if v_public_id is null then
      v_public_id := vault.create_secret(regexp_replace(p_public_key,'\\s','','g'),'mozempresas_mpesa_public_key','M-Pesa X.509 RSA Public Key; secret, never return to clients');
    else
      perform vault.update_secret(v_public_id,regexp_replace(p_public_key,'\\s','','g'),'mozempresas_mpesa_public_key','M-Pesa X.509 RSA Public Key; secret, never return to clients');
    end if;
    v_fields := array_append(v_fields,'public_key');
  end if;
  if v_api_id is null or v_public_id is null then raise exception 'MPESA_CREDENTIALS_REQUIRED'; end if;

  insert into private.mpesa_gateway_config(
    singleton,environment,api_base_url,c2b_port,status_port,c2b_path,status_path,origin,
    service_provider_code,response_url,timeout_ms,sandbox_test_enabled,sandbox_test_msisdn,
    sandbox_test_amount,api_key_secret_id,public_key_secret_id,configured,updated_by,updated_at
  ) values (
    true,v_env,v_url,(p_config->>'c2b_port')::integer,(p_config->>'status_port')::integer,
    p_config->>'c2b_path',p_config->>'status_path',p_config->>'origin',
    p_config->>'service_provider_code',nullif(p_config->>'response_url',''),
    coalesce((p_config->>'timeout_ms')::integer,15000),
    coalesce((p_config->>'sandbox_test_enabled')::boolean,false),
    nullif(p_config->>'sandbox_test_msisdn',''),
    coalesce((p_config->>'sandbox_test_amount')::numeric,10),
    v_api_id,v_public_id,true,v_user,now()
  )
  on conflict (singleton) do update set
    environment=excluded.environment,api_base_url=excluded.api_base_url,
    c2b_port=excluded.c2b_port,status_port=excluded.status_port,
    c2b_path=excluded.c2b_path,status_path=excluded.status_path,origin=excluded.origin,
    service_provider_code=excluded.service_provider_code,response_url=excluded.response_url,
    timeout_ms=excluded.timeout_ms,sandbox_test_enabled=excluded.sandbox_test_enabled,
    sandbox_test_msisdn=excluded.sandbox_test_msisdn,sandbox_test_amount=excluded.sandbox_test_amount,
    api_key_secret_id=excluded.api_key_secret_id,public_key_secret_id=excluded.public_key_secret_id,
    configured=true,updated_by=v_user,updated_at=now();
  v_fields := v_fields || array['environment','gateway','ports','paths','origin','shortcode','callback','test_policy'];
  insert into private.mpesa_gateway_config_audit(actor_user_id,environment,changed_fields)
  values(v_user,v_env,v_fields);
  return public.admin_get_mpesa_gateway_config();
end
$function$;

create or replace function public.get_mpesa_gateway_runtime_config()
returns jsonb
language plpgsql
security definer
set search_path = public, private, vault, pg_temp
as $function$
declare v_cfg private.mpesa_gateway_config%rowtype;
begin
  if coalesce(current_setting('request.jwt.claim.role', true),'') <> 'service_role' then raise exception 'SERVICE_ROLE_REQUIRED'; end if;
  select * into v_cfg from private.mpesa_gateway_config where singleton=true and configured=true;
  if not found then raise exception 'MPESA_NOT_CONFIGURED'; end if;
  return jsonb_build_object(
    'environment',v_cfg.environment,'api_base_url',v_cfg.api_base_url,
    'c2b_port',v_cfg.c2b_port,'status_port',v_cfg.status_port,
    'c2b_path',v_cfg.c2b_path,'status_path',v_cfg.status_path,'origin',v_cfg.origin,
    'service_provider_code',v_cfg.service_provider_code,'response_url',v_cfg.response_url,
    'timeout_ms',v_cfg.timeout_ms,'sandbox_test_enabled',v_cfg.sandbox_test_enabled,
    'sandbox_test_msisdn',v_cfg.sandbox_test_msisdn,'sandbox_test_amount',v_cfg.sandbox_test_amount,
    'api_key',(select decrypted_secret from vault.decrypted_secrets where id=v_cfg.api_key_secret_id),
    'public_key',(select decrypted_secret from vault.decrypted_secrets where id=v_cfg.public_key_secret_id)
  );
end
$function$;

revoke all on function public.admin_get_mpesa_gateway_config() from public, anon;
revoke all on function public.admin_save_mpesa_gateway_config(jsonb,text,text) from public, anon;
revoke all on function public.get_mpesa_gateway_runtime_config() from public, anon, authenticated;
grant execute on function public.admin_get_mpesa_gateway_config() to authenticated;
grant execute on function public.admin_save_mpesa_gateway_config(jsonb,text,text) to authenticated;
grant execute on function public.get_mpesa_gateway_runtime_config() to service_role;
