-- B8-T09: enforce business membership invariants below the server-action layer.
-- Normal members cannot manufacture owner memberships, move membership identities,
-- or bypass the owner-protected UI by calling PostgREST directly.
create or replace function public.guard_business_member_security_b8_t09()
returns trigger
language plpgsql
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_is_super_admin boolean := v_actor is not null and exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  );
begin
  if tg_op = 'INSERT' then
    if new.role not in ('owner','admin','operator','member','viewer') then
      raise exception 'INVALID_BUSINESS_MEMBER_ROLE' using errcode='22023';
    end if;
    if new.role = 'owner'
       and not (
         (new.user_id = v_actor and exists (
           select 1 from public.businesses b
           where b.id = new.business_id and b.owner_id = new.user_id
         ))
         or (current_user = 'postgres' and v_is_super_admin)
       ) then
      raise exception 'OWNER_MEMBERSHIP_REQUIRES_BUSINESS_OWNERSHIP' using errcode='42501';
    end if;
    return new;
  elsif tg_op = 'UPDATE' then
    if new.id is distinct from old.id
       or new.business_id is distinct from old.business_id
       or new.user_id is distinct from old.user_id then
      raise exception 'BUSINESS_MEMBERSHIP_IDENTITY_IMMUTABLE' using errcode='42501';
    end if;
    if new.role not in ('owner','admin','operator','member','viewer') then
      raise exception 'INVALID_BUSINESS_MEMBER_ROLE' using errcode='22023';
    end if;
    if (old.role = 'owner' or new.role = 'owner')
       and not (current_user = 'postgres' and v_is_super_admin) then
      raise exception 'OWNER_MEMBERSHIP_PROTECTED' using errcode='42501';
    end if;
    return new;
  elsif tg_op = 'DELETE' then
    if old.role = 'owner'
       and not (current_user = 'postgres' and v_is_super_admin) then
      raise exception 'OWNER_MEMBERSHIP_PROTECTED' using errcode='42501';
    end if;
    return old;
  end if;
  raise exception 'UNSUPPORTED_BUSINESS_MEMBER_OPERATION';
end;
$function$;

revoke all on function public.guard_business_member_security_b8_t09() from public, anon, authenticated, service_role;
drop trigger if exists guard_business_member_security_b8_t09 on public.business_members;
create trigger guard_business_member_security_b8_t09
before insert or update or delete on public.business_members
for each row execute function public.guard_business_member_security_b8_t09();

-- Invitations can only confer operational roles. Ownership changes have a separate,
-- Super Admin-only transfer workflow and must never be performed by accepting an invite.
create or replace function public.guard_business_invitation_role_b8_t09()
returns trigger
language plpgsql
set search_path = pg_catalog, public, pg_temp
as $function$
begin
  if new.role not in ('admin','operator','member','viewer') then
    raise exception 'INVALID_BUSINESS_INVITATION_ROLE' using errcode='22023';
  end if;
  return new;
end;
$function$;

revoke all on function public.guard_business_invitation_role_b8_t09() from public, anon, authenticated, service_role;
drop trigger if exists guard_business_invitation_role_b8_t09 on public.business_invitations;
create trigger guard_business_invitation_role_b8_t09
before insert on public.business_invitations
for each row execute function public.guard_business_invitation_role_b8_t09();

-- Couple membership and invitation audit to the originating mutation transaction.
create or replace function public.capture_business_member_access_audit_b8_t09()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
begin
  if v_actor is null then
    raise exception 'BUSINESS_ACCESS_AUDIT_ACTOR_REQUIRED' using errcode='42501';
  end if;

  if tg_op = 'UPDATE' then
    if old.role is distinct from new.role
       and old.role <> 'owner' and new.role <> 'owner' then
      insert into public.access_audit_log (
        business_id, actor_user_id, target_user_id, action, role_from, role_to, metadata
      ) values (
        new.business_id, v_actor, new.user_id, 'ROLE_CHANGED', old.role, new.role, '{}'::jsonb
      );
    end if;
  elsif tg_op = 'DELETE' then
    if old.role <> 'owner' then
      insert into public.access_audit_log (
        business_id, actor_user_id, target_user_id, action, role_from, role_to, metadata
      ) values (
        old.business_id, v_actor, old.user_id, 'ACCESS_REVOKED', old.role, null, '{}'::jsonb
      );
    end if;
  end if;
  return null;
end;
$function$;

revoke all on function public.capture_business_member_access_audit_b8_t09() from public, anon, authenticated, service_role;
drop trigger if exists capture_business_member_access_audit_b8_t09 on public.business_members;
create trigger capture_business_member_access_audit_b8_t09
after update of role or delete on public.business_members
for each row execute function public.capture_business_member_access_audit_b8_t09();

create or replace function public.capture_business_invitation_audit_b8_t09()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
begin
  if v_actor is null then
    raise exception 'BUSINESS_INVITATION_AUDIT_ACTOR_REQUIRED' using errcode='42501';
  end if;
  insert into public.access_audit_log (
    business_id, actor_user_id, target_user_id, action, role_from, role_to, metadata
  ) values (
    new.business_id, v_actor, null, 'INVITE_SENT', null, new.role,
    jsonb_build_object('email', lower(new.email))
  );
  return null;
end;
$function$;

revoke all on function public.capture_business_invitation_audit_b8_t09() from public, anon, authenticated, service_role;
drop trigger if exists capture_business_invitation_audit_b8_t09 on public.business_invitations;
create trigger capture_business_invitation_audit_b8_t09
after insert on public.business_invitations
for each row execute function public.capture_business_invitation_audit_b8_t09();

-- Business ownership changes must use the reasoned Super Admin transfer RPC.
-- RLS manager policies scope rows, but they do not constrain individual columns.
create or replace function public.guard_business_owner_change_b8_t09()
returns trigger
language plpgsql
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_is_super_admin boolean := v_actor is not null and exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  );
begin
  if old.owner_id is distinct from new.owner_id
     and not (current_user = 'postgres' and v_is_super_admin) then
    raise exception 'BUSINESS_OWNERSHIP_TRANSFER_REQUIRES_ADMIN_WORKFLOW' using errcode='42501';
  end if;
  return new;
end;
$function$;

revoke all on function public.guard_business_owner_change_b8_t09() from public, anon, authenticated, service_role;
drop trigger if exists guard_business_owner_change_b8_t09 on public.businesses;
create trigger guard_business_owner_change_b8_t09
before update of owner_id on public.businesses
for each row execute function public.guard_business_owner_change_b8_t09();

-- Listing ownership is established on creation. Editing a listing must not
-- silently transfer the owner identity through a direct table update.
create or replace function public.guard_listing_owner_immutable_b8_t09()
returns trigger
language plpgsql
set search_path = pg_catalog, public, pg_temp
as $function$
begin
  if old.owner_id is distinct from new.owner_id then
    raise exception 'LISTING_OWNER_IMMUTABLE' using errcode='42501';
  end if;
  return new;
end;
$function$;

revoke all on function public.guard_listing_owner_immutable_b8_t09() from public, anon, authenticated, service_role;
drop trigger if exists guard_listing_owner_immutable_b8_t09 on public.listings;
create trigger guard_listing_owner_immutable_b8_t09
before update of owner_id on public.listings
for each row execute function public.guard_listing_owner_immutable_b8_t09();
