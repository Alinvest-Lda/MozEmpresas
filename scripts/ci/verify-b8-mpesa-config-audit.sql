do $verify$
declare
  v_audit private.mpesa_gateway_config_change_audit%rowtype;
  v_count integer;
begin
  perform set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
  perform set_config('app.mpesa_config_change_reason','Configuração inicial de teste',true);
  insert into private.mpesa_gateway_config(
    singleton,environment,api_base_url,c2b_port,status_port,c2b_path,status_path,
    origin,service_provider_code,response_url,timeout_ms,sandbox_test_enabled,
    sandbox_test_msisdn,sandbox_test_amount,api_key_secret_id,public_key_secret_id,
    configured,updated_by
  ) values (
    true,'sandbox','http://api.sandbox.vm.co.mz',18352,18353,
    '/ipg/v1x/c2bPayment/singleStage/','/ipg/v1x/queryTransactionStatus/',
    'developer.mpesa.vm.co.mz','171717',null,15000,false,null,10,
    gen_random_uuid(),gen_random_uuid(),true,'00000000-0000-4000-8000-000000000001'
  );

  perform set_config('app.mpesa_config_change_reason','Actualização de ambiente e rotação de API Key',true);
  update private.mpesa_gateway_config
  set environment='production',api_base_url='https://gateway.example.test',
      api_key_secret_id=gen_random_uuid(),
      updated_by='00000000-0000-4000-8000-000000000002',updated_at=now()
  where singleton=true;

  select * into v_audit
  from private.mpesa_gateway_config_change_audit
  where operation='UPDATE'
  order by id desc limit 1;

  if v_audit.actor_user_id <> '00000000-0000-4000-8000-000000000002'
     or v_audit.before_config->>'environment' <> 'sandbox'
     or v_audit.after_config->>'environment' <> 'production'
     or not ('environment'=any(v_audit.changed_fields))
     or not ('api_key'=any(v_audit.changed_fields))
     or v_audit.reason <> 'Actualização de ambiente e rotação de API Key'
     or v_audit.before_config ? 'api_key_secret_id'
     or v_audit.before_config ? 'public_key_secret_id'
     or v_audit.after_config ? 'api_key_secret_id'
     or v_audit.after_config ? 'public_key_secret_id' then
    raise exception 'MPESA_CONFIG_BEFORE_AFTER_AUDIT_INVALID';
  end if;

  select count(*) into v_count from private.mpesa_gateway_config_change_audit;
  if v_count <> 2 then raise exception 'MPESA_CONFIG_AUDIT_EVENT_COUNT_INVALID'; end if;

  begin
    update private.mpesa_gateway_config_change_audit set changed_fields='{}';
    raise exception 'MPESA_CONFIG_AUDIT_UPDATE_WAS_ALLOWED';
  exception when check_violation then
    if sqlerrm <> 'MPESA_CONFIGURATION_AUDIT_IMMUTABLE' then raise; end if;
  end;

  begin
    delete from private.mpesa_gateway_config_change_audit;
    raise exception 'MPESA_CONFIG_AUDIT_DELETE_WAS_ALLOWED';
  exception when check_violation then
    if sqlerrm <> 'MPESA_CONFIGURATION_AUDIT_IMMUTABLE' then raise; end if;
  end;


  begin
    perform public.admin_save_mpesa_gateway_config(
      '{}'::jsonb,null,null,'curto'
    );
    raise exception 'MPESA_CONFIG_SHORT_REASON_ALLOWED';
  exception when others then
    if sqlerrm <> 'INVALID_MPESA_CONFIGURATION_REASON' then raise; end if;
  end;

  if to_regprocedure('public.admin_save_mpesa_gateway_config(jsonb,text,text)') is not null then
    raise exception 'MPESA_CONFIG_LEGACY_SAVE_RPC_STILL_EXISTS';
  end if;

  perform public.admin_save_mpesa_gateway_config(
    '{}'::jsonb,null,null,'Aprovação de configuração de teste'
  );
  select * into v_audit
  from private.mpesa_gateway_config_change_audit
  order by id desc limit 1;
  if v_audit.actor_user_id <> '00000000-0000-4000-8000-000000000001'
     or v_audit.reason <> 'Aprovação de configuração de teste' then
    raise exception 'MPESA_CONFIG_REASONED_WRAPPER_AUDIT_INVALID';
  end if;
  select count(*) into v_count from private.mpesa_gateway_config_change_audit;
  if v_count <> 3 then raise exception 'MPESA_CONFIG_REASONED_WRAPPER_EVENT_MISSING'; end if;

  perform set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000002',true);
  select count(*) into v_count from public.admin_list_mpesa_gateway_config_changes(10);
  if v_count <> 2 then raise exception 'MPESA_CONFIG_AUDIT_READ_RPC_INVALID'; end if;

  perform set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000099',true);
  begin
    perform * from public.admin_list_mpesa_gateway_config_changes(10);
    raise exception 'MPESA_CONFIG_AUDIT_READ_UNAUTHORIZED';
  exception when others then
    if sqlerrm <> 'FORBIDDEN' then raise; end if;
  end;
end;
$verify$;
