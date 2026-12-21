-- B8-T05: quote validity is explicit, operator-defined and enforced end to end.
alter table public.service_requests
  add column if not exists quote_expires_at timestamptz;

alter table public.service_request_admin_events
  add column if not exists old_quote_expires_at timestamptz,
  add column if not exists new_quote_expires_at timestamptz;

create index if not exists service_requests_expiring_quotes_idx
  on public.service_requests(quote_expires_at)
  where status = 'QUOTED' and quote_expires_at is not null;

create or replace function public.admin_update_service_request(
  p_request_id uuid,
  p_status text,
  p_requested_price numeric,
  p_reason text,
  p_quote_expires_at timestamptz default null
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_request public.service_requests%rowtype;
  v_type text;
  v_quote_expires_at timestamptz;
begin
  if v_actor is null or not public.is_super_admin() then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;
  if p_request_id is null or p_status is null
     or length(trim(coalesce(p_reason,''))) < 8
     or length(trim(p_reason)) > 500 then
    raise exception 'INVALID_SERVICE_REQUEST_ADMIN_ACTION' using errcode = '22023';
  end if;
  if p_requested_price is not null and
     (p_requested_price <= 0 or p_requested_price > 100000000) then
    raise exception 'INVALID_SERVICE_REQUEST_PRICE' using errcode = '22023';
  end if;
  if p_status = 'QUOTED' and p_quote_expires_at is not null
     and p_quote_expires_at <= now() then
    raise exception 'SERVICE_REQUEST_QUOTE_EXPIRY_INVALID' using errcode = '22023';
  end if;

  select * into v_request
  from public.service_requests
  where id = p_request_id
  for update;
  if not found then raise exception 'SERVICE_REQUEST_NOT_FOUND'; end if;

  -- Completion must go through the delivery RPC, not a generic status update.
  if p_status = 'COMPLETED' then
    raise exception 'SERVICE_REQUEST_COMPLETION_REQUIRES_DELIVERY' using errcode = '23514';
  end if;

  if p_status is distinct from v_request.status and not (
    case v_request.status
      when 'REQUESTED' then p_status in ('UNDER_REVIEW','CANCELLED')
      when 'UNDER_REVIEW' then p_status in ('QUOTED','CANCELLED')
      when 'QUOTED' then p_status in ('CANCELLED')
      when 'ACCEPTED' then p_status in ('IN_PROGRESS','CANCELLED')
      when 'IN_PROGRESS' then p_status in ('CANCELLED')
      else false
    end
  ) then
    raise exception 'INVALID_SERVICE_REQUEST_TRANSITION' using errcode = '23514';
  end if;

  -- Starting execution is restricted to the operator assigned to this request.
  -- Super Admin status alone does not grant permission to start another operator's work.
  if p_status = 'IN_PROGRESS' and v_request.status is distinct from 'IN_PROGRESS' then
    if v_request.assigned_to is null then
      raise exception 'SERVICE_REQUEST_ASSIGNEE_REQUIRED' using errcode = '23514';
    end if;
    if v_request.assigned_to is distinct from v_actor then
      raise exception 'SERVICE_REQUEST_NOT_ASSIGNEE' using errcode = '42501';
    end if;
  end if;

  if v_request.status in ('ACCEPTED','IN_PROGRESS','COMPLETED','CANCELLED')
     and p_requested_price is distinct from v_request.requested_price then
    raise exception 'SERVICE_REQUEST_QUOTE_LOCKED' using errcode = '23514';
  end if;
  if p_status = 'QUOTED' and (p_requested_price is null or p_requested_price <= 0) then
    raise exception 'SERVICE_REQUEST_QUOTE_REQUIRED' using errcode = '23514';
  end if;

  v_quote_expires_at := case
    when p_status = 'QUOTED' then p_quote_expires_at
    else v_request.quote_expires_at
  end;

  if p_status is not distinct from v_request.status
     and p_requested_price is not distinct from v_request.requested_price
     and v_quote_expires_at is not distinct from v_request.quote_expires_at then
    raise exception 'SERVICE_REQUEST_UNCHANGED' using errcode = '23514';
  end if;

  v_type := case
    when p_status is distinct from v_request.status then 'STATUS_CHANGED'
    else 'QUOTE_UPDATED'
  end;

  update public.service_requests
  set status = p_status,
      requested_price = p_requested_price,
      quote_expires_at = v_quote_expires_at,
      updated_at = now()
  where id = p_request_id;

  insert into public.service_request_admin_events(
    service_request_id, actor_user_id, event_type, old_status, new_status,
    old_requested_price, new_requested_price, old_quote_expires_at,
    new_quote_expires_at, action_reason
  ) values (
    p_request_id, auth.uid(), v_type, v_request.status, p_status,
    v_request.requested_price, p_requested_price, v_request.quote_expires_at,
    v_quote_expires_at, trim(p_reason)
  );
end;
$function$;

drop function if exists public.admin_update_service_request(uuid,text,numeric,text);
revoke all on function public.admin_update_service_request(uuid,text,numeric,text,timestamptz)
  from public, anon;
grant execute on function public.admin_update_service_request(uuid,text,numeric,text,timestamptz)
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
  v_decision_was_applied boolean := false;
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

  if v_request.status = v_next_status then
    select exists (
      select 1
      from public.service_request_status_events
      where service_request_id = p_request_id
        and actor_user_id = v_actor
        and to_status = v_next_status
    ) into v_decision_was_applied;
    if v_decision_was_applied then
      return jsonb_build_object('request_id', p_request_id, 'status', v_next_status, 'already_applied', true);
    end if;
  end if;

  if p_decision = 'ACCEPT' then
    if v_request.status <> 'QUOTED' then
      raise exception 'INVALID_SERVICE_REQUEST_DECISION' using errcode = '23514';
    end if;
    if v_request.requested_price is null or v_request.requested_price <= 0 then
      raise exception 'SERVICE_REQUEST_QUOTE_REQUIRED' using errcode = '23514';
    end if;
    if v_request.quote_expires_at is not null and v_request.quote_expires_at <= now() then
      raise exception 'SERVICE_REQUEST_QUOTE_EXPIRED' using errcode = '23514';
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


-- Keep the requester informed when a quote is issued or its terms change.
create or replace function public.capture_service_request_status_event_f372()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  v_service_name text;
  v_quote_body text;
begin
  if tg_op = 'INSERT' then
    insert into public.service_request_status_events (
      service_request_id, actor_user_id, from_status, to_status
    ) values (new.id, auth.uid(), null, new.status);
    return new;
  end if;

  if new.status is distinct from old.status then
    insert into public.service_request_status_events (
      service_request_id, actor_user_id, from_status, to_status
    ) values (new.id, auth.uid(), old.status, new.status);

    if new.requester_user_id is not null and new.requester_user_id is distinct from auth.uid() then
      select name into v_service_name
      from public.platform_services
      where id = new.service_id;

      v_quote_body := 'A proposta para ' || coalesce(v_service_name, 'o serviço') ||
        ' é de ' || coalesce(new.requested_price::text, 'valor por definir') || ' ' ||
        coalesce(new.currency, 'MZN') ||
        case when new.quote_expires_at is null then '. Sem prazo de aceitação definido.'
          else '. Pode aceitar até ' || to_char(new.quote_expires_at at time zone 'Africa/Maputo', 'DD/MM/YYYY HH24:MI') || ' (hora de Maputo).' end;

      begin
        insert into public.notifications (
          user_id, type, title, body, resource_type, resource_id
        ) values (
          new.requester_user_id,
          'SERVICE_REQUEST_UPDATED',
          case when new.status = 'QUOTED' then 'Nova proposta de serviço disponível'
            else 'Pedido de serviço actualizado' end,
          case when new.status = 'QUOTED' then v_quote_body
            else 'O pedido de ' || coalesce(v_service_name, 'serviço') ||
              ' passou para o estado ' || lower(replace(new.status, '_', ' ')) || '.' end,
          'SERVICE_REQUEST',
          new.id
        );
      exception when others then
        perform public.record_notification_delivery_failure(
          'services', 'capture_service_request_status_event_f372',
          'SERVICE_REQUEST', new.id, sqlstate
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
        where pm.active = true and pm.role = 'super_admin'
          and (new.assigned_to is null or pm.user_id = new.assigned_to)
          and pm.user_id is distinct from new.requester_user_id;
      exception when others then
        perform public.record_notification_delivery_failure(
          'services', 'capture_service_request_status_event_f372',
          'SERVICE_REQUEST', new.id, sqlstate
        );
      end;
    end if;
  end if;

  if new.status = 'QUOTED'
     and old.status = 'QUOTED'
     and (new.requested_price is distinct from old.requested_price
          or new.quote_expires_at is distinct from old.quote_expires_at)
     and new.requester_user_id is not null
     and new.requester_user_id is distinct from auth.uid() then
    select name into v_service_name
    from public.platform_services
    where id = new.service_id;
    v_quote_body := 'A proposta para ' || coalesce(v_service_name, 'o serviço') ||
      ' foi actualizada: ' || coalesce(new.requested_price::text, 'valor por definir') ||
      ' ' || coalesce(new.currency, 'MZN') ||
      case when new.quote_expires_at is null then '. Sem prazo de aceitação definido.'
        else '. Pode aceitar até ' || to_char(new.quote_expires_at at time zone 'Africa/Maputo', 'DD/MM/YYYY HH24:MI') || ' (hora de Maputo).' end;
    begin
      insert into public.notifications (
        user_id, type, title, body, resource_type, resource_id
      ) values (
        new.requester_user_id, 'SERVICE_REQUEST_UPDATED',
        'Proposta de serviço actualizada', v_quote_body,
        'SERVICE_REQUEST', new.id
      );
    exception when others then
      perform public.record_notification_delivery_failure(
        'services', 'capture_service_request_status_event_f372',
        'SERVICE_REQUEST', new.id, sqlstate
      );
    end;
  end if;

  if new.assigned_to is distinct from old.assigned_to then
    select name into v_service_name
    from public.platform_services
    where id = new.service_id;
    begin
      if new.requester_user_id is not null then
        insert into public.notifications (
          user_id, type, title, body, resource_type, resource_id
        ) values (
          new.requester_user_id, 'SERVICE_REQUEST_UPDATED',
          'Responsável do pedido actualizado',
          case when new.assigned_to is null
            then 'O pedido de ' || coalesce(v_service_name, 'serviço') || ' está temporariamente sem responsável atribuído.'
            else 'Foi atribuído um responsável da equipa MozEmpresas ao seu pedido de ' || coalesce(v_service_name, 'serviço') || '.' end,
          'SERVICE_REQUEST', new.id
        );
      end if;

      insert into public.notifications (
        user_id, type, title, body, resource_type, resource_id
      )
      select pm.user_id, 'SERVICE_REQUEST_UPDATED',
        case when pm.user_id = new.assigned_to then 'Novo pedido atribuído' else 'Pedido retirado da sua carteira' end,
        case when pm.user_id = new.assigned_to
          then 'Foi-lhe atribuído um pedido de ' || coalesce(v_service_name, 'serviço') || '. Consulte a fila de Serviços no painel administrativo.'
          else 'O pedido de ' || coalesce(v_service_name, 'serviço') || ' foi reatribuído a outro responsável.' end,
        'SERVICE_REQUEST', new.id
      from public.platform_members pm
      where pm.user_id in (old.assigned_to, new.assigned_to)
        and pm.user_id is not null
        and pm.user_id is distinct from auth.uid()
        and pm.user_id is distinct from new.requester_user_id;
    exception when others then
      perform public.record_notification_delivery_failure(
        'services', 'capture_service_request_status_event_f372',
        'SERVICE_REQUEST', new.id, sqlstate
      );
    end;
  end if;

  return new;
end;
$function$;

drop trigger if exists trg_capture_service_request_status_event_f372
  on public.service_requests;
create trigger trg_capture_service_request_status_event_f372
after insert or update of status, assigned_to, requested_price, quote_expires_at
on public.service_requests
for each row execute function public.capture_service_request_status_event_f372();
