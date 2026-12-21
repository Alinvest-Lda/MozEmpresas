-- B8-T05 integrated tranche: requester quote acceptance/cancellation.
-- The requester, not the platform operator, is the authority for accepting a quote.
create or replace function public.admin_update_service_request(
  p_request_id uuid, p_status text, p_requested_price numeric, p_reason text
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  v_request public.service_requests%rowtype;
  v_type text;
begin
  if auth.uid() is null or not public.is_super_admin() then
    raise exception 'FORBIDDEN';
  end if;
  if p_request_id is null or p_status is null
     or length(trim(coalesce(p_reason,''))) < 8
     or length(trim(p_reason)) > 500 then
    raise exception 'INVALID_SERVICE_REQUEST_ADMIN_ACTION';
  end if;
  if p_requested_price is not null and
     (p_requested_price <= 0 or p_requested_price > 100000000) then
    raise exception 'INVALID_SERVICE_REQUEST_PRICE';
  end if;

  select * into v_request
  from public.service_requests
  where id = p_request_id
  for update;
  if not found then raise exception 'SERVICE_REQUEST_NOT_FOUND'; end if;

  if p_status is distinct from v_request.status and not (
    case v_request.status
      when 'REQUESTED' then p_status in ('UNDER_REVIEW','CANCELLED')
      when 'UNDER_REVIEW' then p_status in ('QUOTED','CANCELLED')
      when 'QUOTED' then p_status in ('CANCELLED')
      when 'ACCEPTED' then p_status in ('IN_PROGRESS','CANCELLED')
      when 'IN_PROGRESS' then p_status in ('COMPLETED','CANCELLED')
      else false
    end
  ) then
    raise exception 'INVALID_SERVICE_REQUEST_TRANSITION';
  end if;

  if v_request.status in ('ACCEPTED','IN_PROGRESS','COMPLETED','CANCELLED')
     and p_requested_price is distinct from v_request.requested_price then
    raise exception 'SERVICE_REQUEST_QUOTE_LOCKED';
  end if;
  if p_status = 'QUOTED' and (p_requested_price is null or p_requested_price <= 0) then
    raise exception 'SERVICE_REQUEST_QUOTE_REQUIRED';
  end if;
  if p_status is not distinct from v_request.status
     and p_requested_price is not distinct from v_request.requested_price then
    raise exception 'SERVICE_REQUEST_UNCHANGED';
  end if;

  v_type := case
    when p_status is distinct from v_request.status then 'STATUS_CHANGED'
    else 'QUOTE_UPDATED'
  end;
  update public.service_requests
  set status = p_status, requested_price = p_requested_price, updated_at = now()
  where id = p_request_id;

  insert into public.service_request_admin_events(
    service_request_id, actor_user_id, event_type, old_status, new_status,
    old_requested_price, new_requested_price, action_reason
  ) values (
    p_request_id, auth.uid(), v_type, v_request.status, p_status,
    v_request.requested_price, p_requested_price, trim(p_reason)
  );
end;
$function$;

revoke all on function public.admin_update_service_request(uuid,text,numeric,text)
  from public, anon;
grant execute on function public.admin_update_service_request(uuid,text,numeric,text)
  to authenticated;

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

  if p_decision = 'ACCEPT' then
    if v_request.status <> 'QUOTED' then
      raise exception 'INVALID_SERVICE_REQUEST_DECISION' using errcode = '23514';
    end if;
    if v_request.requested_price is null or v_request.requested_price <= 0 then
      raise exception 'SERVICE_REQUEST_QUOTE_REQUIRED' using errcode = '23514';
    end if;
    v_next_status := 'ACCEPTED';
  else
    if v_request.status not in ('REQUESTED','UNDER_REVIEW','QUOTED','ACCEPTED') then
      raise exception 'INVALID_SERVICE_REQUEST_DECISION' using errcode = '23514';
    end if;
    v_next_status := 'CANCELLED';
  end if;

  update public.service_requests
  set status = v_next_status, updated_at = now()
  where id = p_request_id;

  return jsonb_build_object(
    'request_id', p_request_id,
    'previous_status', v_request.status,
    'status', v_next_status
  );
end;
$function$;

revoke all on function public.respond_to_service_request(uuid,text)
  from public, anon;
grant execute on function public.respond_to_service_request(uuid,text)
  to authenticated;


-- Extend the existing atomic history trigger with requester-to-operator decisions.
create or replace function public.capture_service_request_status_event_f372()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  v_service_name text;
begin
  if tg_op = 'INSERT' then
    insert into public.service_request_status_events (
      service_request_id, actor_user_id, from_status, to_status
    ) values (
      new.id, auth.uid(), null, new.status
    );
    return new;
  end if;

  if new.status is not distinct from old.status then
    return new;
  end if;

  insert into public.service_request_status_events (
    service_request_id, actor_user_id, from_status, to_status
  ) values (
    new.id, auth.uid(), old.status, new.status
  );

  if new.requester_user_id is not null
     and new.requester_user_id is distinct from auth.uid() then
    select name into v_service_name
    from public.platform_services
    where id = new.service_id;

    begin
      insert into public.notifications (
        user_id, type, title, body, resource_type, resource_id
      ) values (
        new.requester_user_id,
        'SERVICE_REQUEST_UPDATED',
        'Pedido de serviço actualizado',
        'O pedido de ' || coalesce(v_service_name, 'serviço') ||
          ' passou para o estado ' || lower(replace(new.status, '_', ' ')) || '.',
        'SERVICE_REQUEST',
        new.id
      );
    exception when others then
      perform public.record_notification_delivery_failure(
        'services',
        'capture_service_request_status_event_f372',
        'SERVICE_REQUEST',
        new.id,
        sqlstate
      );
    end;
  elsif new.requester_user_id = auth.uid()
        and new.status in ('ACCEPTED','CANCELLED') then
    begin
      insert into public.notifications (
        user_id, type, title, body, resource_type, resource_id
      )
      select
        pm.user_id,
        'SERVICE_REQUEST_UPDATED',
        case when new.status = 'ACCEPTED' then 'Proposta de serviço aceite' else 'Pedido de serviço cancelado' end,
        case when new.status = 'ACCEPTED'
          then 'O solicitante aceitou a proposta. O pedido aguarda início da execução.'
          else 'O solicitante cancelou o pedido de serviço.'
        end,
        'SERVICE_REQUEST',
        new.id
      from public.platform_members pm
      where pm.active = true
        and pm.role = 'super_admin'
        and (new.assigned_to is null or pm.user_id = new.assigned_to)
        and pm.user_id is distinct from new.requester_user_id;
    exception when others then
      perform public.record_notification_delivery_failure(
        'services',
        'capture_service_request_status_event_f372',
        'SERVICE_REQUEST',
        new.id,
        sqlstate
      );
    end;
  end if;

  return new;
end;
$function$;


revoke all on function public.capture_service_request_status_event_f372()
  from public, anon, authenticated;
drop trigger if exists trg_capture_service_request_status_event_f372
  on public.service_requests;
create trigger trg_capture_service_request_status_event_f372
after insert or update of status on public.service_requests
for each row
execute function public.capture_service_request_status_event_f372();
