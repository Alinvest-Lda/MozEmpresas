\set ON_ERROR_STOP on
set request.jwt.claim.role='service_role';

do $$
declare v_cfg jsonb; v_started jsonb; v_finished jsonb; v_def text;
begin
  select jsonb_build_object(
    'api_base_url',api_base_url,'origin',origin,'timeout_ms',timeout_ms,
    'service_provider_code',service_provider_code
  ) into v_cfg from private.mpesa_gateway_config where singleton=true;
  if v_cfg->>'api_base_url'<>'https://api.sandbox.vm.co.mz'
     or v_cfg->>'origin'<>'*' or (v_cfg->>'timeout_ms')::int<>60000
     or v_cfg->>'service_provider_code'<>'171717' then
    raise exception 'MPESA_GUIDE_CONFIG_DEFAULTS_MISMATCH: %',v_cfg;
  end if;
  v_cfg := public.admin_get_mpesa_gateway_config();
  if v_cfg->>'api_base_url'<>'https://api.sandbox.vm.co.mz'
     or v_cfg->>'origin'<>'*' or (v_cfg->>'timeout_ms')::int<>60000
     or v_cfg->>'service_provider_code'<>'171717' then
    raise exception 'MPESA_ADMIN_DEFAULTS_MISMATCH: %',v_cfg;
  end if;
  select pg_get_functiondef('public.admin_save_mpesa_gateway_config(jsonb,text,text)'::regprocedure) into v_def;
  if position('^https://[^/]+$' in v_def)=0 or position('^2588[45][0-9]{7}$' in v_def)=0 then
    raise exception 'MPESA_ADMIN_VALIDATOR_NOT_ALIGNED';
  end if;
  if not exists(select 1 from information_schema.columns where table_schema='public'
    and table_name='mpesa_sandbox_test_runs' and column_name='provider_transaction_id') then
    raise exception 'MPESA_SANDBOX_TRANSACTION_ID_COLUMN_MISSING';
  end if;
end
$$;

insert into public.businesses(id) values
('10000000-0000-4000-8000-000000000001'),
('10000000-0000-4000-8000-000000000002'),
('10000000-0000-4000-8000-000000000003');

insert into public.credit_purchase_requests(
 id,business_id,amount_mzn,credits,status,payment_method,payment_reference
) values
('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001',500,100,'PAYMENT_PENDING','MPESA','ME123456789012'),
('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002',500,100,'PAYMENT_PENDING','MPESA','ME123456789013');

do $$
declare v_started jsonb; v_finished jsonb; v_state text; v_tx text;
begin
  v_started:=public.begin_mpesa_credit_purchase(
    '20000000-0000-4000-8000-000000000001','258841234567','171717'
  );
  if (v_started->>'started')::boolean is not true then raise exception 'MPESA_C2B_RESERVATION_FAILED'; end if;
  v_finished:=public.finish_mpesa_credit_purchase_initiation(
    '20000000-0000-4000-8000-000000000001','ACCEPTED','CONV001','TXN000000001','INS-0','Success'
  );
  if (v_finished->>'settled')::boolean is not true then raise exception 'MPESA_INS0_NOT_SETTLED'; end if;
  if not exists(select 1 from public.credit_purchase_requests
    where id='20000000-0000-4000-8000-000000000001'
      and status='PAID' and mpesa_attempt_state='COMPLETED'
      and provider_transaction_id='TXN000000001') then
    raise exception 'MPESA_INS0_ATOMIC_SETTLEMENT_MISSING';
  end if;

  v_started:=public.begin_mpesa_credit_purchase(
    '20000000-0000-4000-8000-000000000002','258851234567','171717'
  );
  if (v_started->>'started')::boolean is not true then raise exception 'MPESA_UNKNOWN_RESERVATION_FAILED'; end if;
  perform public.finish_mpesa_credit_purchase_initiation(
    '20000000-0000-4000-8000-000000000002','UNKNOWN','CONV002','TXN000000002','INS-9','Pending'
  );
  select mpesa_attempt_state,provider_transaction_id into v_state,v_tx
    from public.credit_purchase_requests where id='20000000-0000-4000-8000-000000000002';
  if v_state<>'UNKNOWN' or v_tx<>'TXN000000002' then
    raise exception 'MPESA_UNKNOWN_TRANSACTION_ID_NOT_PERSISTED';
  end if;
  v_started:=public.begin_mpesa_credit_purchase(
    '20000000-0000-4000-8000-000000000002','258851234567','171717'
  );
  if (v_started->>'started')::boolean is not true
     or v_started->>'payment_reference'<>'ME123456789013' then
    raise exception 'MPESA_SAME_REFERENCE_RETRY_FAILED';
  end if;
end
$$;

insert into public.platform_service_orders(id,business_id,status,renewal_status)
values('30000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000003','PENDING_PAYMENT','NONE');
insert into public.financial_payments(id,business_id,reference,method,status,amount_mzn,currency)
values('40000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000003',
'SERVICE:30000000-0000-4000-8000-000000000001','MPESA','PENDING',100,'MZN');

do $$
declare v_result jsonb;
begin
  v_result:=public.fail_mpesa_platform_service_payment(
    'SERVICE:30000000-0000-4000-8000-000000000001','INS-16','Retry limit exhausted',now()
  );
  if (v_result->>'failed')::boolean is not true
     or not exists(select 1 from public.financial_payments where id='40000000-0000-4000-8000-000000000001' and status='FAILED')
     or not exists(select 1 from public.platform_service_orders where id='30000000-0000-4000-8000-000000000001' and status='FAILED') then
    raise exception 'MPESA_TERMINAL_SERVICE_FAILURE_NOT_ATOMIC';
  end if;
  begin
    perform public.fail_mpesa_platform_service_payment(
      'SERVICE:30000000-0000-4000-8000-000000000001','INS-9','Unknown response',now()
    );
    raise exception 'MPESA_UNKNOWN_CODE_MUST_NOT_BE_TERMINAL';
  exception when others then
    if sqlerrm='MPESA_UNKNOWN_CODE_MUST_NOT_BE_TERMINAL' then raise; end if;
    if sqlerrm<>'MPESA_FAILURE_CODE_NOT_TERMINAL' then raise; end if;
  end;
end
$$;

insert into public.user_payment_settings(user_id,mpesa_msisdn)
values('50000000-0000-4000-8000-000000000001','258841234567');
do $$
begin
  begin
    insert into public.user_payment_settings(user_id,mpesa_msisdn)
    values('50000000-0000-4000-8000-000000000002','258821234567');
    raise exception 'MPESA_INVALID_MSISDN_WAS_ACCEPTED';
  exception when check_violation then null;
  end;
end
$$;

select 'M-PESA GUIDE E2E OK' as result;
