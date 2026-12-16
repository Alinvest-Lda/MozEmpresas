-- B8: durable C2B callback receipt. The callback is unauthenticated by the
-- supplied provider guide, so receipt is audit-only; settlement requires a
-- subsequent authenticated Query Transaction Status check.
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
grant usage on schema private to service_role;

create table if not exists private.mpesa_gateway_callback_events (
  id uuid primary key default gen_random_uuid(),
  provider_transaction_id text not null unique
    check (length(provider_transaction_id) between 3 and 160),
  original_conversation_id text not null
    check (length(original_conversation_id) between 3 and 160),
  third_party_reference text not null
    check (length(third_party_reference) between 1 and 20),
  result_code text not null
    check (length(result_code) between 1 and 32),
  result_description text not null default ''
    check (length(result_description) <= 500),
  response_transaction_status text
    check (response_transaction_status is null or length(response_transaction_status) <= 32),
  processing_status text not null default 'RECEIVED'
    check (processing_status in ('RECEIVED','RECONCILED','IGNORED','CONFLICT')),
  delivery_count integer not null default 1 check (delivery_count > 0),
  first_received_at timestamptz not null default now(),
  last_received_at timestamptz not null default now(),
  reconciled_at timestamptz
);
create index if not exists mpesa_gateway_callback_reference_idx
  on private.mpesa_gateway_callback_events(third_party_reference,last_received_at desc);
alter table private.mpesa_gateway_callback_events enable row level security;
revoke all on private.mpesa_gateway_callback_events from public,anon,authenticated,service_role;
grant select,insert,update on private.mpesa_gateway_callback_events to service_role;

create or replace function public.record_mpesa_gateway_callback(
  p_original_conversation_id text,
  p_third_party_reference text,
  p_provider_transaction_id text,
  p_result_code text,
  p_result_description text default '',
  p_response_transaction_status text default null
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare
  v_event private.mpesa_gateway_callback_events%rowtype;
  v_role text := coalesce(current_setting('request.jwt.claim.role',true),'');
begin
  if v_role <> 'service_role' then raise exception 'SERVICE_ROLE_REQUIRED' using errcode='42501'; end if;
  if p_original_conversation_id is null or length(trim(p_original_conversation_id)) not between 3 and 160
    or p_third_party_reference is null or length(trim(p_third_party_reference)) not between 1 and 20
    or p_provider_transaction_id is null or length(trim(p_provider_transaction_id)) not between 3 and 160
    or p_result_code is null or length(trim(p_result_code)) not between 1 and 32
    or length(coalesce(p_result_description,'')) > 500
    or (p_response_transaction_status is not null and length(p_response_transaction_status)>32) then
    raise exception 'INVALID_MPESA_CALLBACK' using errcode='22023';
  end if;

  insert into private.mpesa_gateway_callback_events(
    original_conversation_id,third_party_reference,provider_transaction_id,
    result_code,result_description,response_transaction_status
  ) values (
    trim(p_original_conversation_id),trim(p_third_party_reference),trim(p_provider_transaction_id),
    trim(p_result_code),coalesce(p_result_description,''),nullif(trim(coalesce(p_response_transaction_status,'')),'')
  )
  on conflict(provider_transaction_id) do update set
    delivery_count=private.mpesa_gateway_callback_events.delivery_count+1,
    last_received_at=now()
  where private.mpesa_gateway_callback_events.original_conversation_id=excluded.original_conversation_id
    and private.mpesa_gateway_callback_events.third_party_reference=excluded.third_party_reference
    and private.mpesa_gateway_callback_events.result_code=excluded.result_code
    and coalesce(private.mpesa_gateway_callback_events.response_transaction_status,'')
      =coalesce(excluded.response_transaction_status,'')
  returning * into v_event;

  if not found then
    raise exception 'MPESA_CALLBACK_TRANSACTION_CONFLICT' using errcode='23505';
  end if;

  return jsonb_build_object(
    'event_id',v_event.id,'duplicate_delivery',v_event.delivery_count>1,
    'third_party_reference',v_event.third_party_reference,
    'provider_transaction_id',v_event.provider_transaction_id,
    'result_code',v_event.result_code,'processing_status',v_event.processing_status
  );
end;
$function$;

create or replace function public.get_mpesa_gateway_callback_for_reference(
  p_third_party_reference text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare v_event private.mpesa_gateway_callback_events%rowtype;
begin
  if coalesce(current_setting('request.jwt.claim.role',true),'') <> 'service_role' then
    raise exception 'SERVICE_ROLE_REQUIRED' using errcode='42501';
  end if;
  select * into v_event from private.mpesa_gateway_callback_events
  where third_party_reference=p_third_party_reference
  order by last_received_at desc limit 1;
  if not found then return null; end if;
  return jsonb_build_object(
    'original_conversation_id',v_event.original_conversation_id,
    'third_party_reference',v_event.third_party_reference,
    'provider_transaction_id',v_event.provider_transaction_id,
    'result_code',v_event.result_code,
    'response_transaction_status',v_event.response_transaction_status,
    'processing_status',v_event.processing_status,
    'delivery_count',v_event.delivery_count
  );
end;
$function$;

create or replace function public.mark_mpesa_gateway_callback_reconciled(
  p_provider_transaction_id text
) returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
begin
  if coalesce(current_setting('request.jwt.claim.role',true),'') <> 'service_role' then
    raise exception 'SERVICE_ROLE_REQUIRED' using errcode='42501';
  end if;
  update private.mpesa_gateway_callback_events
  set processing_status='RECONCILED',reconciled_at=coalesce(reconciled_at,now())
  where provider_transaction_id=p_provider_transaction_id;
  return found;
end;
$function$;

revoke all on function public.record_mpesa_gateway_callback(text,text,text,text,text,text) from public,anon,authenticated;
revoke all on function public.get_mpesa_gateway_callback_for_reference(text) from public,anon,authenticated;
revoke all on function public.mark_mpesa_gateway_callback_reconciled(text) from public,anon,authenticated;
grant execute on function public.record_mpesa_gateway_callback(text,text,text,text,text,text) to service_role;
grant execute on function public.get_mpesa_gateway_callback_for_reference(text) to service_role;
grant execute on function public.mark_mpesa_gateway_callback_reconciled(text) to service_role;
