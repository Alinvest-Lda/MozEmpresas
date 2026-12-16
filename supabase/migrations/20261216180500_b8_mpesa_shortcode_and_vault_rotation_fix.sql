alter table private.mpesa_gateway_config alter column service_provider_code set default '902809';
do $$
declare v_definition text;
begin
 select pg_get_functiondef('private.admin_save_mpesa_gateway_config_internal(jsonb,text,text)'::regprocedure) into v_definition;
 v_definition:=replace(v_definition,'mozempesas_mpesa_public_key','mozempresas_mpesa_public_key');
 execute v_definition;
end $$;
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
