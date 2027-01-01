-- Complete the production forward reconciliation for M-Pesa credit purchases.
-- The earlier manual reconciliation updated the live gateway validator/config row,
-- but the empty-config defaults and strict 84/85/retry contract still needed alignment.
do $defaults$
declare
  v_definition text:=pg_get_functiondef('public.admin_get_mpesa_gateway_config()'::regprocedure);
begin
  v_definition:=replace(v_definition,'http://api.sandbox.vm.co.mz','https://api.sandbox.vm.co.mz');
  v_definition:=replace(v_definition,'developer.mpesa.vm.co.mz','*');
  v_definition:=replace(v_definition,'''timeout_ms'',15000','''timeout_ms'',60000');
  v_definition:=replace(v_definition,'''service_provider_code'',''902809''','''service_provider_code'',''171717''');
  if position('https://api.sandbox.vm.co.mz' in v_definition)=0
     or position('''origin'',''*''' in v_definition)=0
     or position('''service_provider_code'',''171717''' in v_definition)=0 then
    raise exception 'MPESA_GUIDE_DEFAULTS_NOT_ALIGNED';
  end if;
  execute v_definition;
end
$defaults$;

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
  if coalesce(auth.role(),'') <> 'service_role' then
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
  ) then raise exception 'CREDIT_PURCHASE_BUSINESS_ARCHIVED'; end if;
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

revoke all on function public.begin_mpesa_credit_purchase(uuid,text,text)
  from public,anon,authenticated;
grant execute on function public.begin_mpesa_credit_purchase(uuid,text,text)
  to service_role;
