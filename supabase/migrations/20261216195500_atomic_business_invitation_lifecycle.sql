-- Make business invitation creation and acceptance atomic at the database boundary.
-- Direct client writes are removed; authenticated users must use the guarded RPCs.

create or replace function public.create_business_invitation(
  p_business_id uuid,
  p_email text,
  p_role text,
  p_token_hash text
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_email text := lower(trim(coalesce(p_email, '')));
  v_business_id uuid;
  v_invitation_id uuid;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED' using errcode = '42501';
  end if;
  if p_business_id is null
     or v_email = ''
     or v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
     or p_role is null
     or p_role not in ('admin','operator','member','viewer')
     or p_token_hash is null
     or p_token_hash !~ '^[a-f0-9]{64}
    raise exception 'INVALID_BUSINESS_INVITATION' using errcode = '22023';
  end if;

  -- Serialize invitation creation per business, preventing concurrent duplicates.
  select b.id into v_business_id
  from public.businesses b
  where b.id = p_business_id and b.archived_at is null
  for update;
  if v_business_id is null then
    raise exception 'BUSINESS_NOT_AVAILABLE' using errcode = 'P0002';
  end if;

  if not exists (
    select 1 from public.businesses b
    where b.id = p_business_id and b.owner_id = v_actor
  ) and not exists (
    select 1 from public.business_members bm
    where bm.business_id = p_business_id
      and bm.user_id = v_actor
      and bm.role = 'admin'
  ) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;

  if exists (
    select 1 from public.business_invitations i
    where i.business_id = p_business_id
      and lower(i.email) = v_email
      and i.accepted_at is null
      and i.expires_at > statement_timestamp()
  ) then
    raise exception 'BUSINESS_INVITATION_ALREADY_PENDING' using errcode = '23505';
  end if;

  insert into public.business_invitations (
    business_id, email, role, invited_by, token_hash
  ) values (
    p_business_id, v_email, p_role, v_actor, p_token_hash
  ) returning id into v_invitation_id;

  return v_invitation_id;
end;
$function$;

create or replace function public.accept_business_invitation(p_token_hash text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_email text := lower(trim(coalesce(auth.jwt() ->> 'email', '')));
  v_invitation record;
  v_member_id uuid;
begin
  if v_actor is null or v_email = '' then
    raise exception 'AUTHENTICATION_REQUIRED' using errcode = '42501';
  end if;
  if p_token_hash is null or p_token_hash !~ '^[a-f0-9]{64}
    raise exception 'INVALID_OR_EXPIRED_BUSINESS_INVITATION' using errcode = '22023';
  end if;

  select i.id, i.business_id, i.role, i.email
  into v_invitation
  from public.business_invitations i
  where i.token_hash = p_token_hash
    and lower(i.email) = v_email
    and i.accepted_at is null
    and i.expires_at > statement_timestamp()
  for update;

  if not found then
    raise exception 'INVALID_OR_EXPIRED_BUSINESS_INVITATION' using errcode = '22023';
  end if;

  if not exists (
    select 1 from public.businesses b
    where b.id = v_invitation.business_id and b.archived_at is null
  ) then
    raise exception 'BUSINESS_NOT_AVAILABLE' using errcode = 'P0002';
  end if;

  if exists (
    select 1 from public.business_members bm
    where bm.business_id = v_invitation.business_id
      and bm.user_id = v_actor
  ) then
    raise exception 'ALREADY_BUSINESS_MEMBER' using errcode = '23505';
  end if;

  insert into public.business_members (business_id, user_id, role)
  values (v_invitation.business_id, v_actor, v_invitation.role)
  returning id into v_member_id;

  update public.business_invitations
  set accepted_at = statement_timestamp()
  where id = v_invitation.id and accepted_at is null;

  if not found then
    raise exception 'BUSINESS_INVITATION_ALREADY_CONSUMED' using errcode = '40001';
  end if;

  insert into public.access_audit_log (
    business_id, actor_user_id, target_user_id, action, role_from, role_to, metadata
  ) values (
    v_invitation.business_id, v_actor, v_actor, 'INVITE_ACCEPTED', null,
    v_invitation.role, jsonb_build_object('email', v_email)
  );

  return jsonb_build_object(
    'business_id', v_invitation.business_id,
    'role', v_invitation.role,
    'membership_id', v_member_id
  );
end;
$function$;

revoke all on function public.create_business_invitation(uuid, text, text, text) from public, anon, authenticated;
revoke all on function public.accept_business_invitation(text) from public, anon, authenticated;
grant execute on function public.create_business_invitation(uuid, text, text, text) to authenticated;
grant execute on function public.accept_business_invitation(text) to authenticated;

-- Do not allow PostgREST clients to create or consume invitations outside the RPCs.
revoke insert, update on table public.business_invitations from public, anon, authenticated;
revoke insert (id, business_id, email, role, invited_by, token_hash, expires_at, accepted_at, created_at)
  on table public.business_invitations from public, anon, authenticated;
revoke update (accepted_at) on table public.business_invitations from public, anon, authenticated;

drop policy if exists business_invitations_admin_insert on public.business_invitations;
drop policy if exists business_invitations_invitee_accept on public.business_invitations;
drop policy if exists business_invitations_invitee_read on public.business_invitations;
drop policy if exists business_invitations_manage on public.business_invitations;
create policy business_invitations_owner_read
on public.business_invitations
for select to authenticated
using (
  exists (
    select 1 from public.businesses b
    where b.id = business_invitations.business_id
      and b.owner_id = (select auth.uid())
  )
);

-- Membership creation through an invitation must consume the invitation and
-- create its audit record in the same transaction.
drop policy if exists members_insert_invitation on public.business_members;
 then
    raise exception 'INVALID_BUSINESS_INVITATION' using errcode = '22023';
  end if;

  -- Serialize invitation creation per business, preventing concurrent duplicates.
  select b.id into v_business_id
  from public.businesses b
  where b.id = p_business_id and b.archived_at is null
  for update;
  if v_business_id is null then
    raise exception 'BUSINESS_NOT_AVAILABLE' using errcode = 'P0002';
  end if;

  if not exists (
    select 1 from public.businesses b
    where b.id = p_business_id and b.owner_id = v_actor
  ) and not exists (
    select 1 from public.business_members bm
    where bm.business_id = p_business_id
      and bm.user_id = v_actor
      and bm.role = 'admin'
  ) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;

  if exists (
    select 1 from public.business_invitations i
    where i.business_id = p_business_id
      and lower(i.email) = v_email
      and i.accepted_at is null
      and i.expires_at > statement_timestamp()
  ) then
    raise exception 'BUSINESS_INVITATION_ALREADY_PENDING' using errcode = '23505';
  end if;

  insert into public.business_invitations (
    business_id, email, role, invited_by, token_hash
  ) values (
    p_business_id, v_email, p_role, v_actor, p_token_hash
  ) returning id into v_invitation_id;

  return v_invitation_id;
end;
$function$;

create or replace function public.accept_business_invitation(p_token_hash text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_email text := lower(trim(coalesce(auth.jwt() ->> 'email', '')));
  v_invitation record;
  v_member_id uuid;
begin
  if v_actor is null or v_email = '' then
    raise exception 'AUTHENTICATION_REQUIRED' using errcode = '42501';
  end if;
  if p_token_hash is null or p_token_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'INVALID_OR_EXPIRED_BUSINESS_INVITATION' using errcode = '22023';
  end if;

  select i.id, i.business_id, i.role, i.email
  into v_invitation
  from public.business_invitations i
  where i.token_hash = p_token_hash
    and lower(i.email) = v_email
    and i.accepted_at is null
    and i.expires_at > statement_timestamp()
  for update;

  if not found then
    raise exception 'INVALID_OR_EXPIRED_BUSINESS_INVITATION' using errcode = '22023';
  end if;

  if not exists (
    select 1 from public.businesses b
    where b.id = v_invitation.business_id and b.archived_at is null
  ) then
    raise exception 'BUSINESS_NOT_AVAILABLE' using errcode = 'P0002';
  end if;

  if exists (
    select 1 from public.business_members bm
    where bm.business_id = v_invitation.business_id
      and bm.user_id = v_actor
  ) then
    raise exception 'ALREADY_BUSINESS_MEMBER' using errcode = '23505';
  end if;

  insert into public.business_members (business_id, user_id, role)
  values (v_invitation.business_id, v_actor, v_invitation.role)
  returning id into v_member_id;

  update public.business_invitations
  set accepted_at = statement_timestamp()
  where id = v_invitation.id and accepted_at is null;

  if not found then
    raise exception 'BUSINESS_INVITATION_ALREADY_CONSUMED' using errcode = '40001';
  end if;

  insert into public.access_audit_log (
    business_id, actor_user_id, target_user_id, action, role_from, role_to, metadata
  ) values (
    v_invitation.business_id, v_actor, v_actor, 'INVITE_ACCEPTED', null,
    v_invitation.role, jsonb_build_object('email', v_email)
  );

  return jsonb_build_object(
    'business_id', v_invitation.business_id,
    'role', v_invitation.role,
    'membership_id', v_member_id
  );
end;
$function$;

revoke all on function public.create_business_invitation(uuid, text, text, text) from public, anon, authenticated;
revoke all on function public.accept_business_invitation(text) from public, anon, authenticated;
grant execute on function public.create_business_invitation(uuid, text, text, text) to authenticated;
grant execute on function public.accept_business_invitation(text) to authenticated;

-- Do not allow PostgREST clients to create or consume invitations outside the RPCs.
revoke insert, update on table public.business_invitations from anon, authenticated;
revoke insert (id, business_id, email, role, invited_by, token_hash, expires_at, accepted_at, created_at)
  on table public.business_invitations from authenticated;
revoke update (accepted_at) on table public.business_invitations from authenticated;

drop policy if exists business_invitations_admin_insert on public.business_invitations;
drop policy if exists business_invitations_invitee_accept on public.business_invitations;
drop policy if exists business_invitations_manage on public.business_invitations;
create policy business_invitations_owner_read
on public.business_invitations
for select to authenticated
using (
  exists (
    select 1 from public.businesses b
    where b.id = business_invitations.business_id
      and b.owner_id = (select auth.uid())
  )
);

-- Membership creation through an invitation must consume the invitation and
-- create its audit record in the same transaction.
drop policy if exists members_insert_invitation on public.business_members;
 then
    raise exception 'INVALID_OR_EXPIRED_BUSINESS_INVITATION' using errcode = '22023';
  end if;

  select i.id, i.business_id, i.role, i.email
  into v_invitation
  from public.business_invitations i
  where i.token_hash = p_token_hash
    and lower(i.email) = v_email
    and i.accepted_at is null
    and i.expires_at > statement_timestamp()
  for update;

  if not found then
    raise exception 'INVALID_OR_EXPIRED_BUSINESS_INVITATION' using errcode = '22023';
  end if;

  if not exists (
    select 1 from public.businesses b
    where b.id = v_invitation.business_id and b.archived_at is null
  ) then
    raise exception 'BUSINESS_NOT_AVAILABLE' using errcode = 'P0002';
  end if;

  if exists (
    select 1 from public.business_members bm
    where bm.business_id = v_invitation.business_id
      and bm.user_id = v_actor
  ) then
    raise exception 'ALREADY_BUSINESS_MEMBER' using errcode = '23505';
  end if;

  insert into public.business_members (business_id, user_id, role)
  values (v_invitation.business_id, v_actor, v_invitation.role)
  returning id into v_member_id;

  update public.business_invitations
  set accepted_at = statement_timestamp()
  where id = v_invitation.id and accepted_at is null;

  if not found then
    raise exception 'BUSINESS_INVITATION_ALREADY_CONSUMED' using errcode = '40001';
  end if;

  insert into public.access_audit_log (
    business_id, actor_user_id, target_user_id, action, role_from, role_to, metadata
  ) values (
    v_invitation.business_id, v_actor, v_actor, 'INVITE_ACCEPTED', null,
    v_invitation.role, jsonb_build_object('email', v_email)
  );

  return jsonb_build_object(
    'business_id', v_invitation.business_id,
    'role', v_invitation.role,
    'membership_id', v_member_id
  );
end;
$function$;

revoke all on function public.create_business_invitation(uuid, text, text, text) from public, anon, authenticated;
revoke all on function public.accept_business_invitation(text) from public, anon, authenticated;
grant execute on function public.create_business_invitation(uuid, text, text, text) to authenticated;
grant execute on function public.accept_business_invitation(text) to authenticated;

-- Do not allow PostgREST clients to create or consume invitations outside the RPCs.
revoke insert, update on table public.business_invitations from anon, authenticated;
revoke insert (id, business_id, email, role, invited_by, token_hash, expires_at, accepted_at, created_at)
  on table public.business_invitations from authenticated;
revoke update (accepted_at) on table public.business_invitations from authenticated;

drop policy if exists business_invitations_admin_insert on public.business_invitations;
drop policy if exists business_invitations_invitee_accept on public.business_invitations;
drop policy if exists business_invitations_manage on public.business_invitations;
create policy business_invitations_owner_read
on public.business_invitations
for select to authenticated
using (
  exists (
    select 1 from public.businesses b
    where b.id = business_invitations.business_id
      and b.owner_id = (select auth.uid())
  )
);

-- Membership creation through an invitation must consume the invitation and
-- create its audit record in the same transaction.
drop policy if exists members_insert_invitation on public.business_members;
 then
    raise exception 'INVALID_BUSINESS_INVITATION' using errcode = '22023';
  end if;

  -- Serialize invitation creation per business, preventing concurrent duplicates.
  select b.id into v_business_id
  from public.businesses b
  where b.id = p_business_id and b.archived_at is null
  for update;
  if v_business_id is null then
    raise exception 'BUSINESS_NOT_AVAILABLE' using errcode = 'P0002';
  end if;

  if not exists (
    select 1 from public.businesses b
    where b.id = p_business_id and b.owner_id = v_actor
  ) and not exists (
    select 1 from public.business_members bm
    where bm.business_id = p_business_id
      and bm.user_id = v_actor
      and bm.role = 'admin'
  ) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;

  if exists (
    select 1 from public.business_invitations i
    where i.business_id = p_business_id
      and lower(i.email) = v_email
      and i.accepted_at is null
      and i.expires_at > statement_timestamp()
  ) then
    raise exception 'BUSINESS_INVITATION_ALREADY_PENDING' using errcode = '23505';
  end if;

  insert into public.business_invitations (
    business_id, email, role, invited_by, token_hash
  ) values (
    p_business_id, v_email, p_role, v_actor, p_token_hash
  ) returning id into v_invitation_id;

  return v_invitation_id;
end;
$function$;

create or replace function public.accept_business_invitation(p_token_hash text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_email text := lower(trim(coalesce(auth.jwt() ->> 'email', '')));
  v_invitation record;
  v_member_id uuid;
begin
  if v_actor is null or v_email = '' then
    raise exception 'AUTHENTICATION_REQUIRED' using errcode = '42501';
  end if;
  if p_token_hash is null or p_token_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'INVALID_OR_EXPIRED_BUSINESS_INVITATION' using errcode = '22023';
  end if;

  select i.id, i.business_id, i.role, i.email
  into v_invitation
  from public.business_invitations i
  where i.token_hash = p_token_hash
    and lower(i.email) = v_email
    and i.accepted_at is null
    and i.expires_at > statement_timestamp()
  for update;

  if not found then
    raise exception 'INVALID_OR_EXPIRED_BUSINESS_INVITATION' using errcode = '22023';
  end if;

  if not exists (
    select 1 from public.businesses b
    where b.id = v_invitation.business_id and b.archived_at is null
  ) then
    raise exception 'BUSINESS_NOT_AVAILABLE' using errcode = 'P0002';
  end if;

  if exists (
    select 1 from public.business_members bm
    where bm.business_id = v_invitation.business_id
      and bm.user_id = v_actor
  ) then
    raise exception 'ALREADY_BUSINESS_MEMBER' using errcode = '23505';
  end if;

  insert into public.business_members (business_id, user_id, role)
  values (v_invitation.business_id, v_actor, v_invitation.role)
  returning id into v_member_id;

  update public.business_invitations
  set accepted_at = statement_timestamp()
  where id = v_invitation.id and accepted_at is null;

  if not found then
    raise exception 'BUSINESS_INVITATION_ALREADY_CONSUMED' using errcode = '40001';
  end if;

  insert into public.access_audit_log (
    business_id, actor_user_id, target_user_id, action, role_from, role_to, metadata
  ) values (
    v_invitation.business_id, v_actor, v_actor, 'INVITE_ACCEPTED', null,
    v_invitation.role, jsonb_build_object('email', v_email)
  );

  return jsonb_build_object(
    'business_id', v_invitation.business_id,
    'role', v_invitation.role,
    'membership_id', v_member_id
  );
end;
$function$;

revoke all on function public.create_business_invitation(uuid, text, text, text) from public, anon, authenticated;
revoke all on function public.accept_business_invitation(text) from public, anon, authenticated;
grant execute on function public.create_business_invitation(uuid, text, text, text) to authenticated;
grant execute on function public.accept_business_invitation(text) to authenticated;

-- Do not allow PostgREST clients to create or consume invitations outside the RPCs.
revoke insert, update on table public.business_invitations from anon, authenticated;
revoke insert (id, business_id, email, role, invited_by, token_hash, expires_at, accepted_at, created_at)
  on table public.business_invitations from authenticated;
revoke update (accepted_at) on table public.business_invitations from authenticated;

drop policy if exists business_invitations_admin_insert on public.business_invitations;
drop policy if exists business_invitations_invitee_accept on public.business_invitations;
drop policy if exists business_invitations_manage on public.business_invitations;
create policy business_invitations_owner_read
on public.business_invitations
for select to authenticated
using (
  exists (
    select 1 from public.businesses b
    where b.id = business_invitations.business_id
      and b.owner_id = (select auth.uid())
  )
);

-- Membership creation through an invitation must consume the invitation and
-- create its audit record in the same transaction.
drop policy if exists members_insert_invitation on public.business_members;
