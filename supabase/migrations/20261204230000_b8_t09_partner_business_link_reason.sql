-- B8-T09: require a reason for partner-to-business wallet association changes.
-- The existing partner_accounts lifecycle trigger writes immutable before/after state
-- into partner_relationship_audit using app.partner_change_reason.

drop function if exists public.admin_link_partner_business(uuid, uuid);

create or replace function public.admin_link_partner_business(
  p_account_id uuid,
  p_business_id uuid,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_previous_business_id uuid;
  v_reason text := nullif(btrim(p_reason), '');
begin
  if v_actor is null or not exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  ) then
    raise exception 'FORBIDDEN';
  end if;

  if p_account_id is null or v_reason is null
     or length(v_reason) < 8 or length(v_reason) > 500 then
    raise exception 'INVALID_PARTNER_BUSINESS_LINK';
  end if;

  if p_business_id is not null and not exists (
    select 1 from public.businesses b
    where b.id = p_business_id and b.archived_at is null
  ) then
    raise exception 'BUSINESS_NOT_AVAILABLE';
  end if;

  select business_id into v_previous_business_id
  from public.partner_accounts
  where id = p_account_id
  for update;

  if not found then raise exception 'PARTNER_ACCOUNT_NOT_FOUND'; end if;
  if v_previous_business_id is not distinct from p_business_id then raise exception 'UNCHANGED'; end if;

  perform set_config('app.partner_change_reason', v_reason, true);

  update public.partner_accounts
  set business_id = p_business_id, updated_at = now()
  where id = p_account_id;

exception
  when unique_violation then raise exception 'BUSINESS_ALREADY_LINKED_TO_PARTNER';
end;
$function$;

revoke all on function public.admin_link_partner_business(uuid, uuid, text)
  from public, anon;
grant execute on function public.admin_link_partner_business(uuid, uuid, text)
  to authenticated;
