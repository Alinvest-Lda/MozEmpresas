-- B8-T05: requester-side quote response with row locking and retry-safe transitions.
-- Accepting a quote records consent only; it does not create an order or mark any payment as settled.
create or replace function public.respond_to_service_request_quote(
  p_request_id uuid,
  p_decision text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_request public.service_requests%rowtype;
  v_target text;
  v_authorized boolean := false;
begin
  if v_actor is null then
    raise exception 'UNAUTHENTICATED' using errcode = '42501';
  end if;
  if p_request_id is null or p_decision is null or p_decision not in ('ACCEPT','DECLINE') then
    raise exception 'INVALID_SERVICE_QUOTE_DECISION' using errcode = '22023';
  end if;

  select * into v_request
  from public.service_requests
  where id = p_request_id
  for update;
  if not found then
    raise exception 'SERVICE_REQUEST_NOT_FOUND' using errcode = 'P0002';
  end if;

  v_authorized := v_request.requester_user_id = v_actor
    or (
      v_request.requester_business_id is not null
      and (
        exists (
          select 1 from public.businesses b
          where b.id = v_request.requester_business_id
            and b.owner_id = v_actor
            and b.archived_at is null
        )
        or exists (
          select 1 from public.business_members bm
          where bm.business_id = v_request.requester_business_id
            and bm.user_id = v_actor
            and bm.role in ('owner','admin','operator')
        )
      )
    );
  if not v_authorized then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;

  v_target := case when p_decision = 'ACCEPT' then 'ACCEPTED' else 'CANCELLED' end;

  -- A retried form submission is harmless once the same target state is committed.
  if v_request.status = v_target then
    return jsonb_build_object('request_id', v_request.id, 'status', v_target, 'already_processed', true);
  end if;

  if v_request.status <> 'QUOTED' then
    raise exception 'SERVICE_REQUEST_NOT_AWAITING_QUOTE_RESPONSE';
  end if;

  if p_decision = 'ACCEPT' and (v_request.requested_price is null or v_request.requested_price <= 0) then
    raise exception 'SERVICE_REQUEST_QUOTE_INVALID';
  end if;

  update public.service_requests
  set status = v_target, updated_at = now()
  where id = v_request.id;

  return jsonb_build_object(
    'request_id', v_request.id,
    'status', v_target,
    'already_processed', false,
    'payment_required_separately', p_decision = 'ACCEPT'
  );
end;
$function$;

revoke all on function public.respond_to_service_request_quote(uuid,text) from public, anon;
grant execute on function public.respond_to_service_request_quote(uuid,text) to authenticated;
