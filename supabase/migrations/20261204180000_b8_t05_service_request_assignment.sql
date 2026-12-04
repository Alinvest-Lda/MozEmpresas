-- B8-T05: assign bespoke service requests to active platform Super Admins.
alter table public.service_requests
  add column if not exists assigned_to uuid references auth.users(id) on delete set null,
  add column if not exists assigned_at timestamptz;

alter table public.service_request_admin_events
  add column if not exists old_assigned_to uuid references auth.users(id) on delete set null,
  add column if not exists new_assigned_to uuid references auth.users(id) on delete set null;

alter table public.service_request_admin_events
  drop constraint if exists service_request_admin_events_event_type_check;
alter table public.service_request_admin_events
  add constraint service_request_admin_events_event_type_check
  check (event_type in ('STATUS_CHANGED','QUOTE_UPDATED','ASSIGNEE_CHANGED'));

create index if not exists service_requests_assigned_to_status_updated_idx
  on public.service_requests(assigned_to,status,updated_at desc);

create or replace function public.admin_assign_service_request(
  p_request_id uuid,
  p_assignee_id uuid,
  p_reason text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_request public.service_requests%rowtype;
  v_reason text := nullif(trim(coalesce(p_reason,'')),'');
begin
  if v_actor is null or not exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  ) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;
  if p_request_id is null or length(coalesce(v_reason,'')) < 8 or length(v_reason) > 500 then
    raise exception 'INVALID_SERVICE_REQUEST_ASSIGNMENT' using errcode = '22023';
  end if;
  if p_assignee_id is not null and not exists (
    select 1 from public.platform_members pm
    where pm.user_id = p_assignee_id and pm.active = true and pm.role = 'super_admin'
  ) then
    raise exception 'SERVICE_REQUEST_ASSIGNEE_NOT_ACTIVE_SUPER_ADMIN' using errcode = '23514';
  end if;

  select * into v_request
  from public.service_requests
  where id = p_request_id
  for update;
  if not found then
    raise exception 'SERVICE_REQUEST_NOT_FOUND' using errcode = 'P0002';
  end if;
  if v_request.assigned_to is not distinct from p_assignee_id then
    raise exception 'SERVICE_REQUEST_ASSIGNMENT_UNCHANGED' using errcode = '23514';
  end if;

  update public.service_requests
  set assigned_to = p_assignee_id,
      assigned_at = case when p_assignee_id is null then null else now() end,
      updated_at = now()
  where id = p_request_id;

  insert into public.service_request_admin_events(
    service_request_id,actor_user_id,event_type,old_status,new_status,
    old_requested_price,new_requested_price,old_assigned_to,new_assigned_to,action_reason
  ) values (
    p_request_id,v_actor,'ASSIGNEE_CHANGED',v_request.status,v_request.status,
    v_request.requested_price,v_request.requested_price,v_request.assigned_to,p_assignee_id,v_reason
  );

  return jsonb_build_object(
    'request_id',p_request_id,
    'assigned_to',p_assignee_id,
    'previous_assignee',v_request.assigned_to
  );
end;
$function$;

revoke all on function public.admin_assign_service_request(uuid,uuid,text) from public,anon;
grant execute on function public.admin_assign_service_request(uuid,uuid,text) to authenticated;
