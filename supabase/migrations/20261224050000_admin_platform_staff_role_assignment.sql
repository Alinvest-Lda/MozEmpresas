-- Audited assignment of granular internal platform roles.
alter table public.platform_staff_audit_log
  add column if not exists role_from text,
  add column if not exists role_to text;

create or replace function public.admin_set_platform_staff_role(
  p_user_id uuid,
  p_role text,
  p_reason text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_member public.platform_members%rowtype;
  v_active_super_admins integer;
  v_reason text := nullif(left(trim(coalesce(p_reason, '')), 500), '');
  v_allowed_roles text[] := array[
    'super_admin',
    'system_admin',
    'operations_manager',
    'content_manager',
    'commercial_manager',
    'partnerships_manager',
    'intelligence_analyst',
    'auditor'
  ];
begin
  if v_actor is null or not exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  ) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;
  if p_user_id is null or p_role is null or not (p_role = any(v_allowed_roles))
     or length(coalesce(v_reason, '')) < 8 then
    raise exception 'INVALID_PLATFORM_ROLE' using errcode = '22023';
  end if;
  if p_user_id = v_actor then
    raise exception 'SELF_PLATFORM_ROLE_CHANGE_FORBIDDEN' using errcode = '42501';
  end if;

  select * into v_member
  from public.platform_members
  where user_id = p_user_id
  for update;
  if not found then
    raise exception 'PLATFORM_STAFF_NOT_FOUND' using errcode = 'P0002';
  end if;
  if v_member.role = p_role then
    raise exception 'PLATFORM_STAFF_ROLE_UNCHANGED' using errcode = '23514';
  end if;

  if v_member.role = 'super_admin' and p_role <> 'super_admin' and v_member.active then
    select count(*) into v_active_super_admins
    from public.platform_members pm
    join public.profiles p on p.id = pm.user_id
    where pm.active = true and pm.role = 'super_admin' and p.account_status = 'ACTIVE';
    if v_active_super_admins <= 1 then
      raise exception 'LAST_ACTIVE_SUPER_ADMIN_PROTECTED' using errcode = '23514';
    end if;
  end if;

  update public.platform_members
  set role = p_role
  where user_id = p_user_id and role = v_member.role;
  if not found then
    raise exception 'PLATFORM_STAFF_CHANGED' using errcode = '40001';
  end if;

  -- Role changes are security-sensitive: invalidate existing sessions immediately.
  delete from auth.sessions where user_id = p_user_id;

  insert into public.platform_staff_audit_log(
    actor_user_id, target_user_id, role, role_from, role_to,
    active_from, active_to, reason
  ) values (
    v_actor, p_user_id, p_role, v_member.role, p_role,
    v_member.active, v_member.active, v_reason
  );

  return jsonb_build_object(
    'user_id', p_user_id,
    'role_from', v_member.role,
    'role_to', p_role,
    'active', v_member.active
  );
end;
$$;

revoke all on function public.admin_set_platform_staff_role(uuid, text, text) from public, anon;
grant execute on function public.admin_set_platform_staff_role(uuid, text, text) to authenticated;


create or replace function public.admin_add_platform_staff(
  p_user_id uuid,
  p_role text,
  p_reason text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_reason text := nullif(left(trim(coalesce(p_reason, '')), 500), '');
  v_allowed_roles text[] := array[
    'super_admin',
    'system_admin',
    'operations_manager',
    'content_manager',
    'commercial_manager',
    'partnerships_manager',
    'intelligence_analyst',
    'auditor'
  ];
begin
  if v_actor is null or not exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  ) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;
  if p_user_id is null or p_role is null or not (p_role = any(v_allowed_roles))
     or length(coalesce(v_reason, '')) < 8 then
    raise exception 'INVALID_PLATFORM_ROLE' using errcode = '22023';
  end if;
  if p_user_id = v_actor then
    raise exception 'SELF_PLATFORM_ROLE_CHANGE_FORBIDDEN' using errcode = '42501';
  end if;

  perform 1
  from auth.users au
  join public.profiles pr on pr.id = au.id
  where au.id = p_user_id and pr.account_status = 'ACTIVE';
  if not found then
    raise exception 'PLATFORM_USER_NOT_ACTIVE' using errcode = 'P0002';
  end if;

  insert into public.platform_members(user_id, role, active)
  values (p_user_id, p_role, true)
  on conflict (user_id) do nothing;
  if not found then
    raise exception 'PLATFORM_STAFF_ALREADY_EXISTS' using errcode = '23505';
  end if;

  insert into public.platform_staff_audit_log(
    actor_user_id, target_user_id, role, role_from, role_to,
    active_from, active_to, reason
  ) values (
    v_actor, p_user_id, p_role, null, p_role, false, true, v_reason
  );

  return jsonb_build_object('user_id', p_user_id, 'role', p_role, 'active', true);
end;
$$;

revoke all on function public.admin_add_platform_staff(uuid, text, text) from public, anon;
grant execute on function public.admin_add_platform_staff(uuid, text, text) to authenticated;
