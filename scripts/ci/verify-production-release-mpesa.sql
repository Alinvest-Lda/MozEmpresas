-- Gateway configuration rules after the release.
\set ON_ERROR_STOP on
begin;
do $t$
declare
  v jsonb;
  v_base jsonb:='{"environment":"sandbox","api_base_url":"https://api.sandbox.vm.co.mz","c2b_port":18352,"status_port":18353,"c2b_path":"/ipg/v1x/c2bPayment/singleStage/","status_path":"/ipg/v1x/queryTransactionStatus/","origin":"*","service_provider_code":"171717","timeout_ms":60000,"sandbox_test_enabled":true,"sandbox_test_msisdn":"258841234567","sandbox_test_amount":10}';
  v_production jsonb:=v_base||'{"environment":"production","api_base_url":"https://api.vm.co.mz","service_provider_code":"555","sandbox_test_enabled":false}';
  v_key text:=repeat('B',120);
  v_case record;
begin
  perform set_config('request.jwt.claim.sub','c0000000-0000-4000-8000-000000000001',true);
  v:=public.admin_get_mpesa_gateway_config();
  if v->>'api_base_url'<>'https://api.sandbox.vm.co.mz' or v->>'origin'<>'*' or v->>'service_provider_code'<>'171717' or (v->>'has_api_key')::boolean is not true then
    raise exception 'TEST: saved configuration was not aligned: %',v;
  end if;
  for v_case in select * from (values
    ('SANDBOX sem HTTPS',v_base||'{"api_base_url":"http://api.sandbox.vm.co.mz"}',null,null,'INVALID_MPESA_BASE_URL'),
    ('número fora de 84/85',v_base||'{"sandbox_test_msisdn":"258821234567"}',null,null,'INVALID_TEST_MSISDN'),
    ('teste sem número',v_base-'sandbox_test_msisdn',null,null,'SANDBOX_TEST_MSISDN_REQUIRED'),
    ('produção com credenciais de Sandbox',v_production,null,null,'MPESA_ENVIRONMENT_CREDENTIALS_REQUIRED'),
    ('produção noutro servidor',v_production||'{"api_base_url":"https://gateway.example"}',repeat('p',32),v_key,'PRODUCTION_HOST_MISMATCH')
  ) c(label,config,api_key,public_key,expected) loop
    begin
      perform public.admin_save_mpesa_gateway_config(v_case.config,v_case.api_key,v_case.public_key,'Ensaio de validação');
      raise exception 'TEST: accepted %',v_case.label;
    exception when others then
      if sqlerrm not like v_case.expected||'%' then raise; end if;
    end;
  end loop;
  perform public.admin_save_mpesa_gateway_config(v_base,null,E'-----BEGIN PUBLIC KEY-----\n'||v_key||E'\n-----END PUBLIC KEY-----','Rotação da chave pública');
  -- As the API sends it: one JSON value, without the retired per-claim settings.
  perform set_config('request.jwt.claim.sub','',true),set_config('request.jwt.claims','{"role":"service_role","sub":"c0000000-0000-4000-8000-000000000001"}',true);
  v:=public.get_mpesa_gateway_runtime_config();
  if v->>'public_key'<>v_key or v->>'sandbox_test_msisdn'<>'258841234567' then raise exception 'TEST: PEM key was not normalised'; end if;
  perform public.admin_save_mpesa_gateway_config(v_production,repeat('p',32),v_key,'Passagem a produção');
  if to_regprocedure('public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text,text)') is null then
    raise exception 'TEST: the six-argument finish function called by the Edge Function is missing';
  end if;
  if has_function_privilege('anon','public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text,text)','EXECUTE')
     or has_function_privilege('authenticated','public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text,text)','EXECUTE')
     or not has_function_privilege('service_role','public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text,text)','EXECUTE') then
    raise exception 'TEST: the finish function is not restricted to the server';
  end if;
  if position('provider_transaction_id=coalesce(v_tx' in replace(pg_get_functiondef('public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text,text)'::regprocedure),' ',''))=0
     or position('provider_transaction_id=v_tx' in replace((select string_agg(prosrc,'') from pg_proc where pronamespace='public'::regnamespace and proname='confirm_mpesa_credit_purchase'),' ',''))=0 then
    raise exception 'TEST: the transaction number is not recorded';
  end if;
  if position('^2588[45][0-9]{7}' in pg_get_functiondef('public.begin_mpesa_credit_purchase(uuid,text,text)'::regprocedure))=0
     or position('''NOT_STARTED'',''UNKNOWN''' in replace(pg_get_functiondef('public.begin_mpesa_credit_purchase(uuid,text,text)'::regprocedure),' ',''))=0 then
    raise exception 'TEST: credit purchases accept another network or refuse a safe retry';
  end if;
  raise notice 'PRODUCTION_RELEASE_MPESA_OK';
end $t$;
rollback;
