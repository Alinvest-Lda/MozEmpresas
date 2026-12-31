-- M-Pesa alignment with the validated ALINVEST API guide.
-- This migration is intentionally additive and is not applied to production by this change.

alter table private.mpesa_gateway_config
  alter column api_base_url set default 'https://api.sandbox.vm.co.mz',
  alter column origin set default '*',
  alter column timeout_ms set default 60000,
  alter column service_provider_code set default '171717';

update private.mpesa_gateway_config
set api_base_url = case
      when environment = 'sandbox' and api_base_url = 'http://api.sandbox.vm.co.mz'
        then 'https://api.sandbox.vm.co.mz'
      else api_base_url
    end,
    origin = '*',
    timeout_ms = 60000,
    service_provider_code = case when environment = 'sandbox' then '171717' else service_provider_code end,
    updated_at = now()
where singleton = true;

-- Keep the no-row Super Admin defaults consistent with the same guide.
do $$
declare
  v_definition text;
begin
  select pg_get_functiondef('public.admin_get_mpesa_gateway_config()'::regprocedure)
    into v_definition;
  v_definition := replace(v_definition, 'http://api.sandbox.vm.co.mz', 'https://api.sandbox.vm.co.mz');
  v_definition := replace(v_definition, 'developer.mpesa.vm.co.mz', '*');
  v_definition := replace(v_definition, '''timeout_ms'',15000', '''timeout_ms'',60000');
  v_definition := replace(v_definition, '''service_provider_code'',''902809''', '''service_provider_code'',''171717''');
  execute v_definition;
end
$$;

alter table public.credit_purchase_requests
  add column if not exists provider_transaction_id text;

alter table public.credit_purchase_requests
  drop constraint if exists credit_purchase_requests_mpesa_msisdn_check;
alter table public.credit_purchase_requests
  add constraint credit_purchase_requests_mpesa_msisdn_check
  check (mpesa_msisdn is null or mpesa_msisdn ~ '^2588[45][0-9]{7}$');

-- The guide requires alphanumeric references, maximum 20 characters.
create or replace function public.begin_mpesa_credit_purchase(
  p_request_id uuid,
  p_msisdn text,
  p_service_provider_code text
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_request public.credit_purchase_requests%rowtype;
begin
  if coalesce(current_setting('request.jwt.claim.role',true),'') <> 'service_role' then
    raise exception 'SERVICE_ROLE_REQUIRED' using errcode='42501';
  end if;
  if p_request_id is null or p_msisdn is null or p_msisdn !~ '^2588[45][0-9]{7}$'
     or p_service_provider_code is null or p_service_provider_code !~ '^[0-9]{1,12}$' then
    raise exception 'INVALID_MPESA_CREDIT_PURCHASE_INPUT' using errcode='22023';
  end if;

  select * into v_request
  from public.credit_purchase_requests
  where id=p_request_id
  for update;
  if not found then raise exception 'CREDIT_PURCHASE_NOT_FOUND'; end if;
  if exists (
    select 1 from public.businesses b
    where b.id=v_request.business_id and b.archived_at is not null
  ) then
    raise exception 'CREDIT_PURCHASE_BUSINESS_ARCHIVED';
  end if;
  if v_request.payment_method is distinct from 'MPESA' then
    raise exception 'CREDIT_PURCHASE_PAYMENT_METHOD_MISMATCH';
  end if;
  if v_request.status is distinct from 'PAYMENT_PENDING' then
    raise exception 'CREDIT_PURCHASE_NOT_PAYABLE';
  end if;
  if coalesce(v_request.payment_reference,'') !~ '^[A-Za-z0-9]{1,20}$' then
    raise exception 'CREDIT_PURCHASE_REFERENCE_INVALID';
  end if;

  if v_request.mpesa_attempt_state not in ('NOT_STARTED','UNKNOWN') then
    return jsonb_build_object(
      'started',false,'already_started',true,
      'attempt_state',v_request.mpesa_attempt_state,
      'payment_reference',v_request.payment_reference
    );
  end if;

  update public.credit_purchase_requests
  set mpesa_msisdn=p_msisdn,
      mpesa_service_provider_code=p_service_provider_code,
      mpesa_attempt_state='REQUESTING',
      mpesa_initiated_at=now(),
      mpesa_gateway_response_code=null,
      mpesa_gateway_response_desc=null,
      updated_at=now()
  where id=p_request_id;

  return jsonb_build_object(
    'started',true,'already_started',false,
    'request_id',v_request.id,
    'payment_reference',v_request.payment_reference,
    'amount_mzn',v_request.amount_mzn,
    'msisdn',p_msisdn,
    'service_provider_code',p_service_provider_code
  );
end
$function$;

-- Persist the transaction ID returned by the C2B call. INS-0 is the guide's
-- synchronous success signal: atomically settle the purchase and credit its wallet.
create or replace function public.finish_mpesa_credit_purchase_initiation(
  p_request_id uuid,
  p_attempt_state text,
  p_conversation_id text,
  p_provider_transaction_id text,
  p_response_code text,
  p_response_desc text
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_request public.credit_purchase_requests%rowtype;
  v_result jsonb;
  v_tx text := nullif(trim(coalesce(p_provider_transaction_id,'')),'');
begin
  if coalesce(current_setting('request.jwt.claim.role',true),'') <> 'service_role' then
    raise exception 'SERVICE_ROLE_REQUIRED' using errcode='42501';
  end if;
  if p_request_id is null or p_attempt_state not in ('ACCEPTED','REJECTED','UNKNOWN')
     or length(coalesce(p_conversation_id,''))>160
     or length(coalesce(p_response_code,''))>80
     or length(coalesce(p_response_desc,''))>500
     or length(coalesce(v_tx,''))>160 then
    raise exception 'INVALID_MPESA_INITIATION_RESULT' using errcode='22023';
  end if;

  select * into v_request from public.credit_purchase_requests
  where id=p_request_id for update;
  if not found then raise exception 'CREDIT_PURCHASE_NOT_FOUND'; end if;
  if v_request.mpesa_attempt_state in ('ACCEPTED','REJECTED','UNKNOWN','COMPLETED','CANCELLED','EXPIRED') then
    return jsonb_build_object('updated',false,'already_recorded',true,'attempt_state',v_request.mpesa_attempt_state,
      'settled',v_request.status='PAID');
  end if;
  if v_request.mpesa_attempt_state <> 'REQUESTING' then
    raise exception 'MPESA_INITIATION_NOT_RESERVED';
  end if;

  if p_attempt_state='ACCEPTED' then
    if p_response_code <> 'INS-0' or v_tx is null
       or upper(v_tx)='N/A' then
      raise exception 'MPESA_SUCCESS_REQUIRES_TRANSACTION_ID';
    end if;
    v_result := public.confirm_mpesa_credit_purchase(
      v_request.payment_reference,
      v_tx,
      v_request.amount_mzn,
      'MZN',
      jsonb_build_object(
        'source','c2b_single_stage',
        'response_code',p_response_code,
        'conversation_id',nullif(trim(coalesce(p_conversation_id,'')),'')
      )
    );
    update public.credit_purchase_requests
    set mpesa_attempt_state='COMPLETED',
        mpesa_conversation_id=nullif(trim(coalesce(p_conversation_id,'')),''),
        mpesa_gateway_response_code=nullif(trim(coalesce(p_response_code,'')),''),
        mpesa_gateway_response_desc=nullif(trim(coalesce(p_response_desc,'')),''),
        updated_at=now()
    where id=p_request_id;
    return jsonb_build_object('updated',true,'settled',true,'attempt_state','COMPLETED',
      'request_id',p_request_id,'credits_added',v_request.credits,
      'already_processed',coalesce((v_result->>'already_processed')::boolean,false));
  end if;

  update public.credit_purchase_requests
  set mpesa_attempt_state=p_attempt_state,
      provider_transaction_id=coalesce(v_tx,provider_transaction_id),
      mpesa_conversation_id=nullif(trim(coalesce(p_conversation_id,'')),''),
      mpesa_gateway_response_code=nullif(trim(coalesce(p_response_code,'')),''),
      mpesa_gateway_response_desc=nullif(trim(coalesce(p_response_desc,'')),''),
      status=case when p_attempt_state='REJECTED' then 'CANCELLED' else status end,
      updated_at=now()
  where id=p_request_id;

  return jsonb_build_object('updated',true,'settled',false,'attempt_state',p_attempt_state);
end
$function$;

revoke all on function public.begin_mpesa_credit_purchase(uuid,text,text) from public,anon,authenticated;
grant execute on function public.begin_mpesa_credit_purchase(uuid,text,text) to service_role;
revoke all on function public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text) from public,anon,authenticated;
revoke all on function public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text,text) from public,anon,authenticated;
grant execute on function public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text,text) to service_role;

-- Align private payer MSISDN storage and the Super Admin test-contact constraint.
alter table public.user_payment_settings
  drop constraint if exists user_payment_settings_mpesa_msisdn_format_check;
alter table public.user_payment_settings
  add constraint user_payment_settings_mpesa_msisdn_format_check
  check (mpesa_msisdn is null or mpesa_msisdn ~ '^2588[45][0-9]{7}
alter table private.mpesa_gateway_config
  drop constraint if exists mpesa_gateway_test_msisdn_check;
alter table private.mpesa_gateway_config
  add constraint mpesa_gateway_test_msisdn_check
  check (sandbox_test_msisdn is null or sandbox_test_msisdn ~ '^2588[45][0-9]{7}$');

do $$
declare
  v_proc regprocedure;
  v_definition text;
begin
  v_proc := to_regprocedure('public.admin_save_mpesa_gateway_config(jsonb,text,text,text)');
  if v_proc is null then
    v_proc := to_regprocedure('public.admin_save_mpesa_gateway_config(jsonb,text,text)');
  end if;
  if v_proc is not null then
    select pg_get_functiondef(v_proc) into v_definition;
    v_definition := replace(v_definition, '^2588[2-9][0-9]{7}$', '^2588[45][0-9]{7}$');
    v_definition := replace(v_definition, 'v_url !~ ''^https?://[^/]+$''', 'v_url !~ ''^https://[^/]+$''');
    execute v_definition;
  end if;
end
$$;
) not valid;

alter table public.financial_payments
  drop constraint if exists financial_payments_mpesa_customer_msisdn_check;
alter table public.financial_payments
  add constraint financial_payments_mpesa_customer_msisdn_check
  check (mpesa_customer_msisdn is null or mpesa_customer_msisdn ~ '^2588[45][0-9]{7}
alter table private.mpesa_gateway_config
  drop constraint if exists mpesa_gateway_test_msisdn_check;
alter table private.mpesa_gateway_config
  add constraint mpesa_gateway_test_msisdn_check
  check (sandbox_test_msisdn is null or sandbox_test_msisdn ~ '^2588[45][0-9]{7}$');

do $$
declare
  v_proc regprocedure;
  v_definition text;
begin
  v_proc := to_regprocedure('public.admin_save_mpesa_gateway_config(jsonb,text,text,text)');
  if v_proc is null then
    v_proc := to_regprocedure('public.admin_save_mpesa_gateway_config(jsonb,text,text)');
  end if;
  if v_proc is not null then
    select pg_get_functiondef(v_proc) into v_definition;
    v_definition := replace(v_definition, '^2588[2-9][0-9]{7}$', '^2588[45][0-9]{7}$');
    v_definition := replace(v_definition, 'v_url !~ ''^https?://[^/]+$''', 'v_url !~ ''^https://[^/]+$''');
    execute v_definition;
  end if;
end
$$;
) not valid;

-- Align the Super Admin configuration validator and stored test-contact constraint.
alter table private.mpesa_gateway_config
  drop constraint if exists mpesa_gateway_test_msisdn_check;
alter table private.mpesa_gateway_config
  add constraint mpesa_gateway_test_msisdn_check
  check (sandbox_test_msisdn is null or sandbox_test_msisdn ~ '^2588[45][0-9]{7}$');

do $$
declare
  v_proc regprocedure;
  v_definition text;
begin
  v_proc := to_regprocedure('public.admin_save_mpesa_gateway_config(jsonb,text,text,text)');
  if v_proc is null then
    v_proc := to_regprocedure('public.admin_save_mpesa_gateway_config(jsonb,text,text)');
  end if;
  if v_proc is not null then
    select pg_get_functiondef(v_proc) into v_definition;
    v_definition := replace(v_definition, '^2588[2-9][0-9]{7}$', '^2588[45][0-9]{7}$');
    v_definition := replace(v_definition, 'v_url !~ ''^https?://[^/]+$''', 'v_url !~ ''^https://[^/]+$''');
    execute v_definition;
  end if;
end
$$;
