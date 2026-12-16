-- B8-T07: reasoned priority triage for support tickets.
create or replace function public.admin_set_support_ticket_priority(
  p_ticket_id uuid,
  p_priority text,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  v_old_priority text;
begin
  if auth.uid() is null or not public.is_super_admin() then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;
  if p_ticket_id is null or p_priority is null
    or p_priority not in ('LOW','NORMAL','MEDIUM','HIGH','URGENT')
    or length(trim(coalesce(p_reason,''))) < 8
    or length(trim(p_reason)) > 500 then
    raise exception 'INVALID_SUPPORT_PRIORITY';
  end if;

  select priority into v_old_priority
  from public.support_tickets
  where id = p_ticket_id
  for update;
  if not found then raise exception 'SUPPORT_TICKET_NOT_FOUND' using errcode = 'P0002'; end if;
  if v_old_priority is not distinct from p_priority then
    raise exception 'SUPPORT_PRIORITY_UNCHANGED' using errcode = '23514';
  end if;

  perform set_config('app.support_action_reason',trim(p_reason),true);
  update public.support_tickets
  set priority = p_priority,
      updated_at = now()
  where id = p_ticket_id;
end;
$function$;

revoke all on function public.admin_set_support_ticket_priority(uuid,text,text) from public,anon;
grant execute on function public.admin_set_support_ticket_priority(uuid,text,text) to authenticated;
