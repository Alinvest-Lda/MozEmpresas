-- B8-T05: completion is a recorded delivery, not an unsubstantiated status change.
create table if not exists public.service_request_deliveries (
  id uuid primary key default gen_random_uuid(),
  service_request_id uuid not null unique references public.service_requests(id) on delete cascade,
  completed_by uuid not null references auth.users(id) on delete restrict,
  summary text not null check (length(trim(summary)) between 30 and 5000),
  completion_reason text not null check (length(trim(completion_reason)) between 8 and 500),
  completed_at timestamptz not null default now()
);
create index if not exists service_request_deliveries_completed_at_idx
  on public.service_request_deliveries(completed_at desc);
alter table public.service_request_deliveries enable row level security;
revoke all on public.service_request_deliveries from public, anon, authenticated;
grant select on public.service_request_deliveries to authenticated;
create policy "service request participants read delivery"
on public.service_request_deliveries for select to authenticated
using (
  exists (
    select 1 from public.service_requests r
    where r.id = service_request_deliveries.service_request_id
      and (
        r.requester_user_id = (select auth.uid())
        or exists (
          select 1 from public.businesses b
          where b.id = r.requester_business_id and b.owner_id = (select auth.uid())
        )
        or exists (
          select 1 from public.business_members bm
          where bm.business_id = r.requester_business_id
            and bm.user_id = (select auth.uid())
            and bm.role in ('owner','admin','operator')
        )
        or exists (
          select 1 from public.platform_members pm
          where pm.user_id = (select auth.uid())
            and pm.active = true and pm.role = 'super_admin'
        )
      )
  )
);

-- The generic status RPC cannot complete a request without a delivery record.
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
  if auth.uid() is null or not public.is_super_admin() then raise exception 'FORBIDDEN'; end if;
  if p_request_id is null or p_status is null
     or length(trim(coalesce(p_reason,''))) < 8 or length(trim(p_reason)) > 500 then
    raise exception 'INVALID_SERVICE_REQUEST_ADMIN_ACTION';
  end if;
  if p_status = 'COMPLETED' then
    raise exception 'SERVICE_REQUEST_COMPLETION_REQUIRES_DELIVERY';
  end if;
  if p_requested_price is not null and (p_requested_price <= 0 or p_requested_price > 100000000) then
    raise exception 'INVALID_SERVICE_REQUEST_PRICE';
  end if;

  select * into v_request from public.service_requests where id = p_request_id for update;
  if not found then raise exception 'SERVICE_REQUEST_NOT_FOUND'; end if;
  if p_status is distinct from v_request.status and not (
    case v_request.status
      when 'REQUESTED' then p_status in ('UNDER_REVIEW','CANCELLED')
      when 'UNDER_REVIEW' then p_status in ('QUOTED','CANCELLED')
      when 'QUOTED' then p_status in ('CANCELLED')
      when 'ACCEPTED' then p_status in ('IN_PROGRESS','CANCELLED')
      when 'IN_PROGRESS' then p_status in ('CANCELLED')
      else false
    end
  ) then raise exception 'INVALID_SERVICE_REQUEST_TRANSITION'; end if;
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

  v_type := case when p_status is distinct from v_request.status then 'STATUS_CHANGED' else 'QUOTE_UPDATED' end;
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
revoke all on function public.admin_update_service_request(uuid,text,numeric,text) from public, anon;
grant execute on function public.admin_update_service_request(uuid,text,numeric,text) to authenticated;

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
  v_summary text := trim(coalesce(p_summary,''));
  v_reason text := trim(coalesce(p_reason,''));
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
  if v_request.status <> 'IN_PROGRESS' then
    raise exception 'INVALID_SERVICE_REQUEST_TRANSITION' using errcode = '23514';
  end if;
  if v_request.assigned_to is distinct from v_actor then
    raise exception 'SERVICE_REQUEST_NOT_ASSIGNEE' using errcode = '42501';
  end if;

  insert into public.service_request_deliveries(
    service_request_id, completed_by, summary, completion_reason
  ) values (p_request_id, v_actor, v_summary, v_reason);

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
    'completed_at', now()
  );
end;
$function$;
revoke all on function public.admin_complete_service_request(uuid,text,text) from public, anon;
grant execute on function public.admin_complete_service_request(uuid,text,text) to authenticated;
