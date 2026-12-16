-- B8 T11: record the initial service-request state in the immutable
-- operational timeline, while preserving status-change notifications.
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
