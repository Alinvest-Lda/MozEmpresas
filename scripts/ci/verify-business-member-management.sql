\set ON_ERROR_STOP on

-- Owner and administrator may manage team membership.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
set local role authenticated;
do $owner_update$
declare v_count integer;
begin
  update public.business_members set role='viewer'
  where business_id='20000000-0000-4000-8000-000000000001'
    and user_id='10000000-0000-4000-8000-000000000008';
  get diagnostics v_count = row_count;
  if v_count <> 1 then raise exception 'business owner cannot update membership'; end if;
end
$owner_update$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000004',true);
set local role authenticated;
do $admin_update$
declare v_count integer;
begin
  update public.business_members set role='member'
  where business_id='20000000-0000-4000-8000-000000000001'
    and user_id='10000000-0000-4000-8000-000000000008';
  get diagnostics v_count = row_count;
  if v_count <> 1 then raise exception 'business administrator cannot update membership'; end if;
end
$admin_update$;
reset role;

-- Operators retain operational scope but cannot change or revoke memberships.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000003',true);
set local role authenticated;
do $operator_denied$
declare v_count integer; v_admin_scope boolean; v_operational_scope boolean;
begin
  update public.business_members set role='admin'
  where business_id='20000000-0000-4000-8000-000000000001'
    and user_id='10000000-0000-4000-8000-000000000008';
  get diagnostics v_count = row_count;
  if v_count <> 0 then raise exception 'operator changed another member role'; end if;

  delete from public.business_members
  where business_id='20000000-0000-4000-8000-000000000001'
    and user_id='10000000-0000-4000-8000-000000000008';
  get diagnostics v_count = row_count;
  if v_count <> 0 then raise exception 'operator revoked another member'; end if;

  select exists(select 1 from private.user_administered_business_ids()
    where user_administered_business_ids='20000000-0000-4000-8000-000000000001')
    into v_admin_scope;
  if v_admin_scope then raise exception 'operator received team-administration scope'; end if;

  select exists(select 1 from private.user_managed_business_ids()
    where user_managed_business_ids='20000000-0000-4000-8000-000000000001')
    into v_operational_scope;
  if not v_operational_scope then raise exception 'operator lost existing operational scope'; end if;
end
$operator_denied$;
reset role;

-- Ordinary members cannot change or revoke other members either.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000008',true);
set local role authenticated;
do $member_denied$
declare v_count integer;
begin
  update public.business_members set role='admin'
  where business_id='20000000-0000-4000-8000-000000000001'
    and user_id='10000000-0000-4000-8000-000000000004';
  get diagnostics v_count = row_count;
  if v_count <> 0 then raise exception 'ordinary member changed administrator role'; end if;
end
$member_denied$;
reset role;

-- Administrators can revoke ordinary members, but cannot remove the owner.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000004',true);
set local role authenticated;
do $admin_revoke$
declare v_count integer;
begin
  delete from public.business_members
  where business_id='20000000-0000-4000-8000-000000000001'
    and user_id='10000000-0000-4000-8000-000000000008';
  get diagnostics v_count = row_count;
  if v_count <> 1 then raise exception 'administrator cannot revoke ordinary member'; end if;

  delete from public.business_members
  where business_id='20000000-0000-4000-8000-000000000001'
    and user_id='10000000-0000-4000-8000-000000000001';
  get diagnostics v_count = row_count;
  if v_count <> 0 then raise exception 'administrator removed business owner'; end if;
end
$admin_revoke$;
reset role;

-- Only owner/admin receive the dedicated administration function's scope.
do $privileges$
begin
  if has_function_privilege('authenticated','private.user_administered_business_ids()','EXECUTE') is not true then
    raise exception 'authenticated cannot resolve business administration scope';
  end if;
  if has_function_privilege('anon','private.user_administered_business_ids()','EXECUTE') then
    raise exception 'anon can resolve business administration scope';
  end if;
end
$privileges$;
