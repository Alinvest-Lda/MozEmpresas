-- B8-T05: make requester decisions and delivery completion safe to retry.
-- A retry after a lost response returns success only when the exact same
-- actor and decision/delivery have already been committed.

create or replace function public.respond_to_service_request(
  p_request_id uuid,
  p_decision text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_request public.service_requests%rowtype;
  v_next_status text;
  v_last_event_actor uuid;
  v_last_event_status text;
begin
  if v_actor is null then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if p_request_id is null or p_decision is null or p_decision not in ('ACCEPT','CANCEL') then
    raise exception 'INVALID_SERVICE_REQUEST_DECISION' using errcode = '22023';
  end if;

  select * into v_request
  from public.service_requests
  where id = p_request_id
  for update;
  if not found then raise exception 'SERVICE_REQUEST_NOT_FOUND' using errcode = 'P0002'; end if;
  if v_request.requester_user_id is distinct from v_actor then
    raise exception 'SERVICE_REQUEST_NOT_REQUESTER' using errcode = '42501';
  end if;

  v_next_status := case when p_decision = 'ACCEPT' then 'ACCEPTED' else 'CANCELLED' end;

  -- State is authoritative: a requester can only reach these terminal
  -- decision states through this RPC, so replaying the same decision is safe.
  if v_request.status = v_next_status then
    select actor_user_id, to_status
      into v_last_event_actor, v_last_event_status
    from public.service_request_status_events
    where service_request_id = p_request_id
    order by created_at desc, id desc
    limit 1;
    if v_last_event_actor = v_actor and v_last_event_status = v_next_status then
    return jsonb_build_object(
      'request_id', p_request_id,
      'previous_status', v_request.status,
      'status', v_next_status,
      'already_applied', true
    );
    end if;
  end if;

  if p_decision = 'ACCEPT' then
    if v_request.status <> 'QUOTED' then
      raise exception 'INVALID_SERVICE_REQUEST_DECISION' using errcode = '23514';
    end if;
    if v_request.requested_price is null or v_request.requested_price <= 0 then
      raise exception 'SERVICE_REQUEST_QUOTE_REQUIRED' using errcode = '23514';
    end if;
  else
    if v_request.status not in ('REQUESTED','UNDER_REVIEW','QUOTED','ACCEPTED') then
      raise exception 'INVALID_SERVICE_REQUEST_DECISION' using errcode = '23514';
    end if;
  end if;

  update public.service_requests
  set status = v_next_status, updated_at = now()
  where id = p_request_id;

  return jsonb_build_object(
    'request_id', p_request_id,
    'previous_status', v_request.status,
    'status', v_next_status,
    'already_applied', false
  );
end;
$function$;

revoke all on function public.respond_to_service_request(uuid,text) from public, anon;
grant execute on function public.respond_to_service_request(uuid,text) to authenticated;


create or replace function public.admin_complete_service_request(
  p_request_id uuid,
  p_summary text,
  p_reason text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_request public.service_requests%rowtype;
  v_delivery public.service_request_deliveries%rowtype;
  v_summary text := trim(coalesce(p_summary,''));
  v_reason text := trim(coalesce(p_reason,''));
  v_completed_at timestamptz;
begin
  if v_actor is null or not public.is_super_admin() then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;
  if p_request_id is null or length(v_summary) < 30 or length(v_summary) > 5000 then
    raise exception 'SERVICE_REQUEST_COMPLETION_SUMMARY_REQUIRED' using errcode = '22023';
  end if;
  if length(v_reason) < 8 or length(v_reason) > 500 then
    raise exception 'INVALID_SERVICE_REQUEST_ADMIN_ACTION' using errcode = '22023';
  end if;

  select * into v_request
  from public.service_requests
  where id = p_request_id
  for update;
  if not found then raise exception 'SERVICE_REQUEST_NOT_FOUND'; end if;

  -- Exact replay by the same assignee is acknowledged without creating a
  -- second delivery or audit event. Different content remains a conflict.
  if v_request.status = 'COMPLETED' then
    select * into v_delivery
    from public.service_request_deliveries
    where service_request_id = p_request_id;
    if found
       and v_delivery.completed_by = v_actor
       and v_delivery.summary = v_summary
       and v_delivery.completion_reason = v_reason then
      return jsonb_build_object(
        'request_id', p_request_id,
        'status', 'COMPLETED',
        'completed_at', v_delivery.completed_at,
        'already_applied', true
      );
    end if;
    raise exception 'INVALID_SERVICE_REQUEST_TRANSITION' using errcode = '23514';
  end if;

  if v_request.status <> 'IN_PROGRESS' then
    raise exception 'INVALID_SERVICE_REQUEST_TRANSITION' using errcode = '23514';
  end if;
  if v_request.assigned_to is distinct from v_actor then
    raise exception 'SERVICE_REQUEST_NOT_ASSIGNEE' using errcode = '42501';
  end if;

  insert into public.service_request_deliveries(
    service_request_id, completed_by, summary, completion_reason
  ) values (p_request_id, v_actor, v_summary, v_reason)
  returning completed_at into v_completed_at;

  update public.service_requests
  set status = 'COMPLETED', updated_at = now()
  where id = p_request_id;

  insert into public.service_request_admin_events(
    service_request_id, actor_user_id, event_type, old_status, new_status,
    old_requested_price, new_requested_price, old_assigned_to, new_assigned_to, action_reason
  ) values (
    p_request_id, v_actor, 'STATUS_CHANGED', v_request.status, 'COMPLETED',
    v_request.requested_price, v_request.requested_price, v_request.assigned_to,
    v_request.assigned_to, v_reason
  );

  return jsonb_build_object(
    'request_id', p_request_id,
    'status', 'COMPLETED',
    'completed_at', v_completed_at,
    'already_applied', false
  );
end;
$function$;

revoke all on function public.admin_complete_service_request(uuid,text,text) from public, anon;
grant execute on function public.admin_complete_service_request(uuid,text,text) to authenticated;
