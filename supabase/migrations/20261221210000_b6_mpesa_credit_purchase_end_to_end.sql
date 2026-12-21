-- B6.12: complete the credit-purchase C2B initiation and authenticated status settlement path.
-- The inbound callback remains an untrusted receipt only; wallet crediting is performed
-- exclusively after authenticated Query Transaction Status reconciliation.

alter table public.credit_purchase_requests
  add column if not exists mpesa_msisdn text,
  add column if not exists mpesa_service_provider_code text,
  add column if not exists mpesa_conversation_id text,
  add column if not exists mpesa_attempt_state text not null default 'NOT_STARTED',
  add column if not exists mpesa_gateway_response_code text,
  add column if not exists mpesa_gateway_response_desc text,
  add column if not exists mpesa_initiated_at timestamptz,
  add column if not exists mpesa_status_checked_at timestamptz,
  add column if not exists mpesa_status_check_count integer not null default 0;

alter table public.credit_purchase_requests
  drop constraint if exists credit_purchase_requests_mpesa_attempt_state_check;
alter table public.credit_purchase_requests
  add constraint credit_purchase_requests_mpesa_attempt_state_check
  check (mpesa_attempt_state in ('NOT_STARTED','REQUESTING','ACCEPTED','REJECTED','UNKNOWN','COMPLETED','CANCELLED','EXPIRED'));

alter table public.credit_purchase_requests
  drop constraint if exists credit_purchase_requests_mpesa_msisdn_check;
alter table public.credit_purchase_requests
  add constraint credit_purchase_requests_mpesa_msisdn_check
  check (mpesa_msisdn is null or mpesa_msisdn ~ '^2588[2-9][0-9]{7}$');

alter table public.credit_purchase_requests
  drop constraint if exists credit_purchase_requests_mpesa_status_check_count_check;
alter table public.credit_purchase_requests
  add constraint credit_purchase_requests_mpesa_status_check_count_check
  check (mpesa_status_check_count >= 0);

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
  if p_request_id is null or p_msisdn is null or p_msisdn !~ '^2588[2-9][0-9]{7}$'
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
  if nullif(trim(coalesce(v_request.payment_reference,'')),'') is null
     or length(v_request.payment_reference)>20 then
    raise exception 'CREDIT_PURCHASE_REFERENCE_INVALID';
  end if;

  if v_request.mpesa_attempt_state <> 'NOT_STARTED' then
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

create or replace function public.finish_mpesa_credit_purchase_initiation(
  p_request_id uuid,
  p_attempt_state text,
  p_conversation_id text,
  p_response_code text,
  p_response_desc text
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
  if p_request_id is null or p_attempt_state not in ('ACCEPTED','REJECTED','UNKNOWN')
     or length(coalesce(p_conversation_id,''))>160
     or length(coalesce(p_response_code,''))>80
     or length(coalesce(p_response_desc,''))>500 then
    raise exception 'INVALID_MPESA_INITIATION_RESULT' using errcode='22023';
  end if;

  select * into v_request from public.credit_purchase_requests
  where id=p_request_id for update;
  if not found then raise exception 'CREDIT_PURCHASE_NOT_FOUND'; end if;
  if v_request.mpesa_attempt_state in ('ACCEPTED','REJECTED','UNKNOWN','COMPLETED','CANCELLED','EXPIRED') then
    return jsonb_build_object('updated',false,'already_recorded',true,'attempt_state',v_request.mpesa_attempt_state);
  end if;
  if v_request.mpesa_attempt_state <> 'REQUESTING' then
    raise exception 'MPESA_INITIATION_NOT_RESERVED';
  end if;

  update public.credit_purchase_requests
  set mpesa_attempt_state=p_attempt_state,
      mpesa_conversation_id=nullif(trim(coalesce(p_conversation_id,'')),''),
      mpesa_gateway_response_code=nullif(trim(coalesce(p_response_code,'')),''),
      mpesa_gateway_response_desc=nullif(trim(coalesce(p_response_desc,'')),''),
      status=case when p_attempt_state='REJECTED' then 'CANCELLED' else status end,
      updated_at=now()
  where id=p_request_id;

  return jsonb_build_object('updated',true,'attempt_state',p_attempt_state);
end
$function$;

create or replace function public.reconcile_mpesa_credit_purchase(
  p_request_id uuid,
  p_returned_third_party_reference text,
  p_provider_transaction_id text,
  p_transaction_status text,
  p_response_code text,
  p_response_desc text,
  p_checked_at timestamptz,
  p_payload jsonb default '{}'::jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_request public.credit_purchase_requests%rowtype;
  v_result jsonb;
  v_tx text := nullif(trim(coalesce(p_provider_transaction_id,'')),'');
  v_status text := nullif(trim(coalesce(p_transaction_status,'')),'');
begin
  if coalesce(current_setting('request.jwt.claim.role',true),'') <> 'service_role' then
    raise exception 'SERVICE_ROLE_REQUIRED' using errcode='42501';
  end if;
  if p_request_id is null or p_returned_third_party_reference is null
     or length(p_returned_third_party_reference) not between 1 and 20
     or v_status not in ('Completed','Cancelled','Expired','N/A')
     or p_response_code is null or length(p_response_code)>80
     or length(coalesce(p_response_desc,''))>500 or p_checked_at is null then
    raise exception 'INVALID_MPESA_CREDIT_STATUS' using errcode='22023';
  end if;

  select * into v_request from public.credit_purchase_requests
  where id=p_request_id for update;
  if not found then raise exception 'CREDIT_PURCHASE_NOT_FOUND'; end if;
  if v_request.payment_method is distinct from 'MPESA'
     or v_request.payment_reference is distinct from p_returned_third_party_reference then
    raise exception 'CREDIT_PURCHASE_REFERENCE_MISMATCH';
  end if;

  if v_request.status='PAID' then
    if v_request.provider_transaction_id is distinct from v_tx then
      raise exception 'CREDIT_PURCHASE_ALREADY_SETTLED_WITH_DIFFERENT_TRANSACTION';
    end if;
    update public.credit_purchase_requests
    set mpesa_status_checked_at=p_checked_at,
        mpesa_status_check_count=mpesa_status_check_count+1,
        mpesa_gateway_response_code=p_response_code,
        mpesa_gateway_response_desc=nullif(p_response_desc,'')
    where id=p_request_id;
    return jsonb_build_object('settled',true,'already_processed',true,'request_id',p_request_id);
  end if;

  if v_request.status <> 'PAYMENT_PENDING'
     or v_request.mpesa_attempt_state not in ('ACCEPTED','UNKNOWN','REQUESTING') then
    raise exception 'CREDIT_PURCHASE_NOT_RECONCILABLE';
  end if;

  if p_response_code='INS-0' and v_status in ('Cancelled','Expired') then
    update public.credit_purchase_requests
    set status='CANCELLED',
        mpesa_attempt_state=case when v_status='Cancelled' then 'CANCELLED' else 'EXPIRED' end,
        mpesa_status_checked_at=p_checked_at,
        mpesa_status_check_count=mpesa_status_check_count+1,
        mpesa_gateway_response_code=p_response_code,
        mpesa_gateway_response_desc=nullif(p_response_desc,''),
        updated_at=p_checked_at
    where id=p_request_id;
    return jsonb_build_object('settled',false,'terminal',true,'request_id',p_request_id);
  end if;

  if p_response_code='INS-0' and v_status='Completed' and v_tx is not null then
    v_result := public.confirm_mpesa_credit_purchase(
      v_request.payment_reference,
      v_tx,
      v_request.amount_mzn,
      'MZN',
      coalesce(p_payload,'{}'::jsonb)
    );
    update public.credit_purchase_requests
    set mpesa_attempt_state='COMPLETED',
        mpesa_status_checked_at=p_checked_at,
        mpesa_status_check_count=mpesa_status_check_count+1,
        mpesa_gateway_response_code=p_response_code,
        mpesa_gateway_response_desc=nullif(p_response_desc,''),
        updated_at=p_checked_at
    where id=p_request_id;
    return jsonb_build_object(
      'settled',true,'already_processed',coalesce((v_result->>'already_processed')::boolean,false),
      'request_id',p_request_id,'credits_added',v_request.credits
    );
  end if;

  update public.credit_purchase_requests
  set mpesa_status_checked_at=p_checked_at,
      mpesa_status_check_count=mpesa_status_check_count+1,
      mpesa_gateway_response_code=p_response_code,
      mpesa_gateway_response_desc=nullif(p_response_desc,''),
      mpesa_attempt_state=case when v_request.mpesa_attempt_state='REQUESTING' then 'UNKNOWN' else v_request.mpesa_attempt_state end,
      updated_at=p_checked_at
  where id=p_request_id;

  return jsonb_build_object('settled',false,'pending',true,'request_id',p_request_id);
end
$function$;

revoke all on function public.begin_mpesa_credit_purchase(uuid,text,text) from public,anon,authenticated;
revoke all on function public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text) from public,anon,authenticated;
revoke all on function public.reconcile_mpesa_credit_purchase(uuid,text,text,text,text,text,timestamptz,jsonb) from public,anon,authenticated;
grant execute on function public.begin_mpesa_credit_purchase(uuid,text,text) to service_role;
grant execute on function public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text) to service_role;
grant execute on function public.reconcile_mpesa_credit_purchase(uuid,text,text,text,text,text,timestamptz,jsonb) to service_role;


-- Read-only operational visibility for Super Admins; the callback table remains private.
create or replace function public.admin_list_mpesa_credit_gateway_callbacks(p_limit integer default 100)
returns table (
  id uuid,
  provider_transaction_id text,
  third_party_reference text,
  original_conversation_id text,
  result_code text,
  result_description text,
  processing_status text,
  delivery_count integer,
  first_received_at timestamptz,
  last_received_at timestamptz,
  reconciled_at timestamptz
)
language plpgsql
security definer
set search_path = public, private, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_limit integer := least(greatest(coalesce(p_limit,100),1),200);
begin
  if v_actor is null or not exists (
    select 1 from public.platform_members pm
    where pm.user_id=v_actor and pm.active=true and pm.role='super_admin'
  ) then
    raise exception 'FORBIDDEN';
  end if;

  return query
  select e.id,e.provider_transaction_id,e.third_party_reference,
         e.original_conversation_id,e.result_code,e.result_description,
         e.processing_status,e.delivery_count,e.first_received_at,
         e.last_received_at,e.reconciled_at
  from private.mpesa_gateway_callback_events e
  where exists (
    select 1 from public.credit_purchase_requests r
    where r.payment_method='MPESA'
      and r.payment_reference=e.third_party_reference
  )
  order by e.last_received_at desc
  limit v_limit;
end
$function$;

revoke all on function public.admin_list_mpesa_credit_gateway_callbacks(integer) from public,anon;
grant execute on function public.admin_list_mpesa_credit_gateway_callbacks(integer) to authenticated;
