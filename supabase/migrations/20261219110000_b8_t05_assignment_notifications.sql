-- B8-T05: assignment changes now close the operational notification loop.
-- The existing assignment RPC still validates active Super Admin assignees and
-- writes the before/after assignment audit in the same transaction.
-- B8-T05 integrated assignment accountability: requester, outgoing assignee
-- and incoming assignee are notified atomically with the assignment update.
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

  if new.assigned_to is distinct from old.assigned_to then
    select name into v_service_name
    from public.platform_services
    where id = new.service_id;

    begin
      if new.requester_user_id is not null then
        insert into public.notifications (
          user_id, type, title, body, resource_type, resource_id
        ) values (
          new.requester_user_id,
          'SERVICE_REQUEST_UPDATED',
          'Responsável do pedido actualizado',
          case
            when new.assigned_to is null then 'O pedido de ' || coalesce(v_service_name, 'serviço') || ' está temporariamente sem responsável atribuído.'
            else 'Foi atribuído um responsável da equipa MozEmpresas ao seu pedido de ' || coalesce(v_service_name, 'serviço') || '.'
          end,
          'SERVICE_REQUEST',
          new.id
        );
      end if;

      insert into public.notifications (
        user_id, type, title, body, resource_type, resource_id
      )
      select
        pm.user_id,
        'SERVICE_REQUEST_UPDATED',
        case when pm.user_id = new.assigned_to then 'Novo pedido atribuído' else 'Pedido retirado da sua carteira' end,
        case when pm.user_id = new.assigned_to
          then 'Foi-lhe atribuído um pedido de ' || coalesce(v_service_name, 'serviço') || '. Consulte a fila de Serviços no painel administrativo.'
          else 'O pedido de ' || coalesce(v_service_name, 'serviço') || ' foi reatribuído a outro responsável.'
        end,
        'SERVICE_REQUEST',
        new.id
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

revoke all on function public.capture_service_request_status_event_f372()
  from public, anon, authenticated;

drop trigger if exists trg_capture_service_request_status_event_f372
  on public.service_requests;
create trigger trg_capture_service_request_status_event_f372
after insert or update of status, assigned_to on public.service_requests
for each row
execute function public.capture_service_request_status_event_f372();
