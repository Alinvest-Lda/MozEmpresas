-- Complete the business invitation lifecycle with an auditable revocation path.
alter table public.business_invitations
  add column if not exists revoked_at timestamptz,
  add column if not exists revoked_by uuid references public.profiles(id) on delete set null;

alter table public.business_invitations
  add constraint business_invitation_revocation_pair
  check ((revoked_at is null and revoked_by is null) or (revoked_at is not null and revoked_by is not null));

alter table public.business_invitations
  add constraint business_invitation_cannot_be_accepted_and_revoked
  check (not (accepted_at is not null and revoked_at is not null));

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
  if v_actor is null then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;
  if not exists (select 1 from public.profiles p where p.id=v_actor and coalesce(p.account_status,'ACTIVE')='ACTIVE')
    or public.is_partner_account() then raise exception 'ACCOUNT_NOT_ELIGIBLE' using errcode='42501'; end if;
  if p_business_id is null or v_email='' or v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
    or p_role not in ('admin','operator','member','viewer')
    or p_token_hash is null or p_token_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'INVALID_BUSINESS_INVITATION' using errcode='22023';
  end if;

  select b.id into v_business_id from public.businesses b
  where b.id=p_business_id and b.archived_at is null for update;
  if v_business_id is null then raise exception 'BUSINESS_NOT_AVAILABLE' using errcode='P0002'; end if;
  if not exists(select 1 from public.businesses b where b.id=p_business_id and b.owner_id=v_actor)
    and not exists(select 1 from public.business_members bm where bm.business_id=p_business_id and bm.user_id=v_actor and bm.role='admin') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  if exists(select 1 from public.business_invitations i where i.business_id=p_business_id
    and lower(i.email)=v_email and i.accepted_at is null and i.revoked_at is null and i.expires_at>statement_timestamp()) then
    raise exception 'BUSINESS_INVITATION_ALREADY_PENDING' using errcode='23505';
  end if;

  insert into public.business_invitations(business_id,email,role,invited_by,token_hash)
  values(p_business_id,v_email,p_role,v_actor,p_token_hash) returning id into v_invitation_id;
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
  v_email text := lower(trim(coalesce(auth.jwt()->>'email','')));
  v_invitation record;
  v_member_id uuid;
begin
  if v_actor is null or v_email='' then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;
  if not exists(select 1 from public.profiles p where p.id=v_actor and coalesce(p.account_status,'ACTIVE')='ACTIVE')
    or public.is_partner_account() then raise exception 'ACCOUNT_NOT_ELIGIBLE' using errcode='42501'; end if;
  if p_token_hash is null or p_token_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'INVALID_OR_EXPIRED_BUSINESS_INVITATION' using errcode='22023';
  end if;

  select i.id,i.business_id,i.role,i.email into v_invitation
  from public.business_invitations i
  where i.token_hash=p_token_hash and lower(i.email)=v_email and i.accepted_at is null
    and i.revoked_at is null and i.expires_at>statement_timestamp()
  for update;
  if not found then raise exception 'INVALID_OR_EXPIRED_BUSINESS_INVITATION' using errcode='22023'; end if;
  if not exists(select 1 from public.businesses b where b.id=v_invitation.business_id and b.archived_at is null) then
    raise exception 'BUSINESS_NOT_AVAILABLE' using errcode='P0002';
  end if;
  if exists(select 1 from public.business_members bm where bm.business_id=v_invitation.business_id and bm.user_id=v_actor) then
    raise exception 'ALREADY_BUSINESS_MEMBER' using errcode='23505';
  end if;

  insert into public.business_members(business_id,user_id,role)
  values(v_invitation.business_id,v_actor,v_invitation.role) returning id into v_member_id;
  update public.business_invitations set accepted_at=statement_timestamp() where id=v_invitation.id and accepted_at is null and revoked_at is null;
  if not found then raise exception 'BUSINESS_INVITATION_ALREADY_CONSUMED' using errcode='40001'; end if;

  insert into public.access_audit_log(business_id,actor_user_id,target_user_id,action,role_from,role_to,metadata)
  values(v_invitation.business_id,v_actor,v_actor,'INVITE_ACCEPTED',null,v_invitation.role,jsonb_build_object('email',v_email));
  return jsonb_build_object('business_id',v_invitation.business_id,'role',v_invitation.role,'membership_id',v_member_id);
end;
$function$;

create or replace function public.revoke_business_invitation(p_invitation_id uuid,p_reason text)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid:=auth.uid();
  v_invitation public.business_invitations%rowtype;
  v_is_admin boolean;
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and coalesce(p.account_status,'ACTIVE')='ACTIVE')
    or public.is_partner_account() then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  if p_invitation_id is null or length(trim(coalesce(p_reason,'')))<8 or length(trim(p_reason))>500 then
    raise exception 'INVALID_INVITATION_REVOCATION' using errcode='22023';
  end if;

  select * into v_invitation from public.business_invitations where id=p_invitation_id for update;
  if not found then raise exception 'INVITATION_NOT_FOUND' using errcode='P0002'; end if;
  v_is_admin:=exists(select 1 from public.businesses b where b.id=v_invitation.business_id and b.owner_id=v_actor)
    or exists(select 1 from public.business_members bm where bm.business_id=v_invitation.business_id and bm.user_id=v_actor and bm.role='admin');
  if not v_is_admin then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  if v_invitation.accepted_at is not null or v_invitation.revoked_at is not null or v_invitation.expires_at<=statement_timestamp() then
    raise exception 'INVITATION_NOT_PENDING' using errcode='23514';
  end if;

  update public.business_invitations set revoked_at=statement_timestamp(),revoked_by=v_actor
  where id=p_invitation_id and accepted_at is null and revoked_at is null;
  if not found then raise exception 'INVITATION_NOT_PENDING' using errcode='40001'; end if;

  insert into public.access_audit_log(business_id,actor_user_id,target_user_id,action,role_from,role_to,metadata)
  values(v_invitation.business_id,v_actor,null,'INVITE_REVOKED',v_invitation.role,null,
    jsonb_build_object('email',lower(v_invitation.email),'invitation_id',v_invitation.id,'reason',trim(p_reason)));
end;
$function$;

revoke all on function public.create_business_invitation(uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.create_business_invitation(uuid,text,text,text) to authenticated;
revoke all on function public.accept_business_invitation(text) from public,anon,authenticated;
grant execute on function public.accept_business_invitation(text) to authenticated;
revoke all on function public.revoke_business_invitation(uuid,text) from public,anon,authenticated;
grant execute on function public.revoke_business_invitation(uuid,text) to authenticated;
