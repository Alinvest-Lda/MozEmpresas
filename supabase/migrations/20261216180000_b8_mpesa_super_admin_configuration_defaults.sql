-- B8: align the Super Admin M-Pesa configuration with ALINVEST's confirmed account shortcode.
alter table private.mpesa_gateway_config alter column service_provider_code set default '902809';

create or replace function public.admin_get_mpesa_gateway_config()
returns jsonb language plpgsql security definer
set search_path=public,private,auth,pg_temp
as $function$
declare v_user uuid:=auth.uid(); v_cfg private.mpesa_gateway_config%rowtype;
begin
 if v_user is null or not exists(select 1 from public.platform_members where user_id=v_user and role='super_admin' and active=true) then raise exception 'SUPER_ADMIN_REQUIRED'; end if;
 select * into v_cfg from private.mpesa_gateway_config where singleton=true;
 if not found then
  return jsonb_build_object('configured',false,'environment','sandbox','api_base_url','http://api.sandbox.vm.co.mz',
   'c2b_port',18352,'status_port',18353,'c2b_path','/ipg/v1x/c2bPayment/singleStage/',
   'status_path','/ipg/v1x/queryTransactionStatus/','origin','developer.mpesa.vm.co.mz',
   'service_provider_code','902809','timeout_ms',15000,'sandbox_test_enabled',false,
   'sandbox_test_msisdn',null,'sandbox_test_amount',500,'has_api_key',false,'has_public_key',false);
 end if;
 return jsonb_build_object('configured',v_cfg.configured,'environment',v_cfg.environment,'api_base_url',v_cfg.api_base_url,
  'c2b_port',v_cfg.c2b_port,'status_port',v_cfg.status_port,'c2b_path',v_cfg.c2b_path,'status_path',v_cfg.status_path,
  'origin',v_cfg.origin,'service_provider_code',v_cfg.service_provider_code,'response_url',v_cfg.response_url,
  'timeout_ms',v_cfg.timeout_ms,'sandbox_test_enabled',v_cfg.sandbox_test_enabled,
  'sandbox_test_msisdn',v_cfg.sandbox_test_msisdn,'sandbox_test_amount',v_cfg.sandbox_test_amount,
  'has_api_key',v_cfg.api_key_secret_id is not null,'has_public_key',v_cfg.public_key_secret_id is not null,
  'updated_at',v_cfg.updated_at);
end $function$;

create or replace function private.admin_save_mpesa_gateway_config_internal(
 p_config jsonb,p_api_key text default null,p_public_key text default null
) returns jsonb language plpgsql security definer
set search_path=public,private,auth,vault,pg_temp
as $function$
declare
 v_user uuid:=auth.uid(); v_old private.mpesa_gateway_config%rowtype;
 v_api_id uuid; v_public_id uuid; v_env text; v_url text; v_fields text[]:='{}';
begin
 if v_user is null or not exists(select 1 from public.platform_members where user_id=v_user and role='super_admin' and active=true) then raise exception 'SUPER_ADMIN_REQUIRED'; end if;
 if jsonb_typeof(p_config)<>'object' then raise exception 'INVALID_CONFIGURATION'; end if;
 v_env:=coalesce(p_config->>'environment','sandbox'); v_url:=trim(coalesce(p_config->>'api_base_url',''));
 if v_env not in ('sandbox','production') then raise exception 'INVALID_MPESA_ENVIRONMENT'; end if;
 if v_url !~ '^https?://[^/]+$' then raise exception 'INVALID_MPESA_BASE_URL'; end if;
 if v_env='production' and v_url !~ '^https://' then raise exception 'PRODUCTION_REQUIRES_HTTPS'; end if;
 if v_env='sandbox' and split_part(split_part(v_url,'://',2),'/',1)<>'api.sandbox.vm.co.mz' then raise exception 'SANDBOX_HOST_MISMATCH'; end if;
 if length(coalesce(p_config->>'service_provider_code','')) not between 1 and 12 or coalesce(p_config->>'service_provider_code','') !~ '^[0-9]+$' then raise exception 'INVALID_SHORTCODE'; end if;
 if coalesce(p_config->>'c2b_path','') !~ '^/[A-Za-z0-9/_-]+/$' or coalesce(p_config->>'status_path','') !~ '^/[A-Za-z0-9/_-]+/$' then raise exception 'INVALID_API_PATH'; end if;
 if coalesce(p_config->>'origin','') !~ '^[A-Za-z0-9.*_-]+$' then raise exception 'INVALID_ORIGIN'; end if;
 if coalesce((p_config->>'c2b_port')::integer,0) not between 1 and 65535 or coalesce((p_config->>'status_port')::integer,0) not between 1 and 65535 then raise exception 'INVALID_API_PORT'; end if;
 if coalesce((p_config->>'timeout_ms')::integer,15000) not between 3000 and 60000 then raise exception 'INVALID_TIMEOUT'; end if;
 if nullif(p_config->>'response_url','') is not null and (p_config->>'response_url') !~ '^https://' then raise exception 'RESPONSE_URL_REQUIRES_HTTPS'; end if;
 if nullif(p_config->>'sandbox_test_msisdn','') is not null and (p_config->>'sandbox_test_msisdn') !~ '^2588[2-9][0-9]{7}
 if coalesce((p_config->>'sandbox_test_amount')::numeric,500)<=0 then raise exception 'INVALID_TEST_AMOUNT'; end if;
 if p_api_key is not null and p_api_key<>'' and length(p_api_key)<>32 then raise exception 'INVALID_MPESA_API_KEY_LENGTH'; end if;
 if p_public_key is not null and p_public_key<>'' and length(regexp_replace(p_public_key,'\\s','','g'))<100 then raise exception 'INVALID_MPESA_PUBLIC_KEY'; end if;
 select * into v_old from private.mpesa_gateway_config where singleton=true for update;
 v_api_id:=v_old.api_key_secret_id; v_public_id:=v_old.public_key_secret_id;
 if p_api_key is not null and p_api_key<>'' then
  if v_api_id is null then v_api_id:=vault.create_secret(p_api_key,'mozempresas_mpesa_api_key','M-Pesa API Key; secret, never return to clients');
  else perform vault.update_secret(v_api_id,p_api_key,'mozempresas_mpesa_api_key','M-Pesa API Key; secret, never return to clients'); end if;
  v_fields:=array_append(v_fields,'api_key');
 end if;
 if p_public_key is not null and p_public_key<>'' then
  if v_public_id is null then v_public_id:=vault.create_secret(regexp_replace(p_public_key,'\\s','','g'),'mozempresas_mpesa_public_key','M-Pesa X.509 RSA Public Key; secret, never return to clients');
  else perform vault.update_secret(v_public_id,regexp_replace(p_public_key,'\\s','','g'),'mozempresas_mpesa_public_key','M-Pesa X.509 RSA Public Key; secret, never return to clients'); end if;
  v_fields:=array_append(v_fields,'public_key');
 end if;
 if v_api_id is null or v_public_id is null then raise exception 'MPESA_CREDENTIALS_REQUIRED'; end if;
 insert into private.mpesa_gateway_config(singleton,environment,api_base_url,c2b_port,status_port,c2b_path,status_path,origin,service_provider_code,response_url,timeout_ms,sandbox_test_enabled,sandbox_test_msisdn,sandbox_test_amount,api_key_secret_id,public_key_secret_id,configured,updated_by,updated_at)
 values(true,v_env,v_url,(p_config->>'c2b_port')::integer,(p_config->>'status_port')::integer,p_config->>'c2b_path',p_config->>'status_path',p_config->>'origin',p_config->>'service_provider_code',nullif(p_config->>'response_url',''),coalesce((p_config->>'timeout_ms')::integer,15000),coalesce((p_config->>'sandbox_test_enabled')::boolean,false),nullif(p_config->>'sandbox_test_msisdn',''),coalesce((p_config->>'sandbox_test_amount')::numeric,500),v_api_id,v_public_id,true,v_user,now())
 on conflict(singleton) do update set environment=excluded.environment,api_base_url=excluded.api_base_url,c2b_port=excluded.c2b_port,status_port=excluded.status_port,c2b_path=excluded.c2b_path,status_path=excluded.status_path,origin=excluded.origin,service_provider_code=excluded.service_provider_code,response_url=excluded.response_url,timeout_ms=excluded.timeout_ms,sandbox_test_enabled=excluded.sandbox_test_enabled,sandbox_test_msisdn=excluded.sandbox_test_msisdn,sandbox_test_amount=excluded.sandbox_test_amount,api_key_secret_id=excluded.api_key_secret_id,public_key_secret_id=excluded.public_key_secret_id,configured=true,updated_by=v_user,updated_at=now();
 v_fields:=v_fields||array['environment','gateway','ports','paths','origin','shortcode','callback','test_policy'];
 insert into private.mpesa_gateway_config_audit(actor_user_id,environment,changed_fields) values(v_user,v_env,v_fields);
 return public.admin_get_mpesa_gateway_config();
 if nullif(p_config->>'sandbox_test_msisdn','') is not null and (p_config->>'sandbox_test_msisdn') !~ '^2588[2-9][0-9]{7}
 if coalesce((p_config->>'sandbox_test_enabled')::boolean,false) and nullif(p_config->>'sandbox_test_msisdn','') is null then raise exception 'SANDBOX_TEST_MSISDN_REQUIRED'; end if;
 if coalesce((p_config->>'sandbox_test_amount')::numeric,500)<=0 then raise exception 'INVALID_TEST_AMOUNT'; end if;
 if p_api_key is not null and p_api_key<>'' and length(p_api_key)<>32 then raise exception 'INVALID_MPESA_API_KEY_LENGTH'; end if;
 if p_public_key is not null and p_public_key<>'' and length(regexp_replace(p_public_key,'\\s','','g'))<100 then raise exception 'INVALID_MPESA_PUBLIC_KEY'; end if;
 select * into v_old from private.mpesa_gateway_config where singleton=true for update;
 v_api_id:=v_old.api_key_secret_id; v_public_id:=v_old.public_key_secret_id;
 if p_api_key is not null and p_api_key<>'' then
  if v_api_id is null then v_api_id:=vault.create_secret(p_api_key,'mozempresas_mpesa_api_key','M-Pesa API Key; secret, never return to clients');
  else perform vault.update_secret(v_api_id,p_api_key,'mozempresas_mpesa_api_key','M-Pesa API Key; secret, never return to clients'); end if;
  v_fields:=array_append(v_fields,'api_key');
 end if;
 if p_public_key is not null and p_public_key<>'' then
  if v_public_id is null then v_public_id:=vault.create_secret(regexp_replace(p_public_key,'\\s','','g'),'mozempresas_mpesa_public_key','M-Pesa X.509 RSA Public Key; secret, never return to clients');
  else perform vault.update_secret(v_public_id,regexp_replace(p_public_key,'\\s','','g'),'mozempresas_mpesa_public_key','M-Pesa X.509 RSA Public Key; secret, never return to clients'); end if;
  v_fields:=array_append(v_fields,'public_key');
 end if;
 if v_api_id is null or v_public_id is null then raise exception 'MPESA_CREDENTIALS_REQUIRED'; end if;
 insert into private.mpesa_gateway_config(singleton,environment,api_base_url,c2b_port,status_port,c2b_path,status_path,origin,service_provider_code,response_url,timeout_ms,sandbox_test_enabled,sandbox_test_msisdn,sandbox_test_amount,api_key_secret_id,public_key_secret_id,configured,updated_by,updated_at)
 values(true,v_env,v_url,(p_config->>'c2b_port')::integer,(p_config->>'status_port')::integer,p_config->>'c2b_path',p_config->>'status_path',p_config->>'origin',p_config->>'service_provider_code',nullif(p_config->>'response_url',''),coalesce((p_config->>'timeout_ms')::integer,15000),coalesce((p_config->>'sandbox_test_enabled')::boolean,false),nullif(p_config->>'sandbox_test_msisdn',''),coalesce((p_config->>'sandbox_test_amount')::numeric,500),v_api_id,v_public_id,true,v_user,now())
 on conflict(singleton) do update set environment=excluded.environment,api_base_url=excluded.api_base_url,c2b_port=excluded.c2b_port,status_port=excluded.status_port,c2b_path=excluded.c2b_path,status_path=excluded.status_path,origin=excluded.origin,service_provider_code=excluded.service_provider_code,response_url=excluded.response_url,timeout_ms=excluded.timeout_ms,sandbox_test_enabled=excluded.sandbox_test_enabled,sandbox_test_msisdn=excluded.sandbox_test_msisdn,sandbox_test_amount=excluded.sandbox_test_amount,api_key_secret_id=excluded.api_key_secret_id,public_key_secret_id=excluded.public_key_secret_id,configured=true,updated_by=v_user,updated_at=now();
 v_fields:=v_fields||array['environment','gateway','ports','paths','origin','shortcode','callback','test_policy'];
 insert into private.mpesa_gateway_config_audit(actor_user_id,environment,changed_fields) values(v_user,v_env,v_fields);
 return public.admin_get_mpesa_gateway_config();
end $function$;
 then raise exception 'INVALID_TEST_MSISDN'; end if;
 if coalesce((p_config->>'sandbox_test_enabled')::boolean,false) and nullif(p_config->>'sandbox_test_msisdn','') is null then raise exception 'SANDBOX_TEST_MSISDN_REQUIRED'; end if;
end $function$;
 if coalesce((p_config->>'sandbox_test_enabled')::boolean,false) and nullif(p_config->>'sandbox_test_msisdn','') is null then raise exception 'SANDBOX_TEST_MSISDN_REQUIRED'; end if;
 if coalesce((p_config->>'sandbox_test_amount')::numeric,500)<=0 then raise exception 'INVALID_TEST_AMOUNT'; end if;
 if p_api_key is not null and p_api_key<>'' and length(p_api_key)<>32 then raise exception 'INVALID_MPESA_API_KEY_LENGTH'; end if;
 if p_public_key is not null and p_public_key<>'' and length(regexp_replace(p_public_key,'\\s','','g'))<100 then raise exception 'INVALID_MPESA_PUBLIC_KEY'; end if;
 select * into v_old from private.mpesa_gateway_config where singleton=true for update;
 v_api_id:=v_old.api_key_secret_id; v_public_id:=v_old.public_key_secret_id;
 if p_api_key is not null and p_api_key<>'' then
  if v_api_id is null then v_api_id:=vault.create_secret(p_api_key,'mozempresas_mpesa_api_key','M-Pesa API Key; secret, never return to clients');
  else perform vault.update_secret(v_api_id,p_api_key,'mozempresas_mpesa_api_key','M-Pesa API Key; secret, never return to clients'); end if;
  v_fields:=array_append(v_fields,'api_key');
 end if;
 if p_public_key is not null and p_public_key<>'' then
  if v_public_id is null then v_public_id:=vault.create_secret(regexp_replace(p_public_key,'\\s','','g'),'mozempresas_mpesa_public_key','M-Pesa X.509 RSA Public Key; secret, never return to clients');
  else perform vault.update_secret(v_public_id,regexp_replace(p_public_key,'\\s','','g'),'mozempresas_mpesa_public_key','M-Pesa X.509 RSA Public Key; secret, never return to clients'); end if;
  v_fields:=array_append(v_fields,'public_key');
 end if;
 if v_api_id is null or v_public_id is null then raise exception 'MPESA_CREDENTIALS_REQUIRED'; end if;
 insert into private.mpesa_gateway_config(singleton,environment,api_base_url,c2b_port,status_port,c2b_path,status_path,origin,service_provider_code,response_url,timeout_ms,sandbox_test_enabled,sandbox_test_msisdn,sandbox_test_amount,api_key_secret_id,public_key_secret_id,configured,updated_by,updated_at)
 values(true,v_env,v_url,(p_config->>'c2b_port')::integer,(p_config->>'status_port')::integer,p_config->>'c2b_path',p_config->>'status_path',p_config->>'origin',p_config->>'service_provider_code',nullif(p_config->>'response_url',''),coalesce((p_config->>'timeout_ms')::integer,15000),coalesce((p_config->>'sandbox_test_enabled')::boolean,false),nullif(p_config->>'sandbox_test_msisdn',''),coalesce((p_config->>'sandbox_test_amount')::numeric,500),v_api_id,v_public_id,true,v_user,now())
 on conflict(singleton) do update set environment=excluded.environment,api_base_url=excluded.api_base_url,c2b_port=excluded.c2b_port,status_port=excluded.status_port,c2b_path=excluded.c2b_path,status_path=excluded.status_path,origin=excluded.origin,service_provider_code=excluded.service_provider_code,response_url=excluded.response_url,timeout_ms=excluded.timeout_ms,sandbox_test_enabled=excluded.sandbox_test_enabled,sandbox_test_msisdn=excluded.sandbox_test_msisdn,sandbox_test_amount=excluded.sandbox_test_amount,api_key_secret_id=excluded.api_key_secret_id,public_key_secret_id=excluded.public_key_secret_id,configured=true,updated_by=v_user,updated_at=now();
 v_fields:=v_fields||array['environment','gateway','ports','paths','origin','shortcode','callback','test_policy'];
 insert into private.mpesa_gateway_config_audit(actor_user_id,environment,changed_fields) values(v_user,v_env,v_fields);
 return public.admin_get_mpesa_gateway_config();
end $function$;
