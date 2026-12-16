-- B8-T09: expose secret-free M-Pesa configuration audit history to Super Admins.

create or replace function public.admin_list_mpesa_gateway_config_changes(p_limit integer default 30)
returns table (
  id bigint,
  actor_user_id uuid,
  operation text,
  before_config jsonb,
  after_config jsonb,
  changed_fields text[],
  changed_at timestamptz
)
language plpgsql
security definer
set search_path = public, private, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_limit integer := least(greatest(coalesce(p_limit, 30), 1), 100);
begin
  if v_actor is null or not exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  ) then
    raise exception 'FORBIDDEN';
  end if;

  return query
  select a.id, a.actor_user_id, a.operation, a.before_config, a.after_config,
         a.changed_fields, a.changed_at
  from private.mpesa_gateway_config_change_audit a
  order by a.id desc
  limit v_limit;
end;
$function$;

revoke all on function public.admin_list_mpesa_gateway_config_changes(integer)
  from public, anon;
grant execute on function public.admin_list_mpesa_gateway_config_changes(integer)
  to authenticated;
