\set ON_ERROR_STOP on

-- Owner and administrator may manage team membership.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
set role authenticated;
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

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000004',false);
set role authenticated;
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
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000003',false);
set role authenticated;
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
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000008',false);
set role authenticated;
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
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000004',false);
set role authenticated;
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

-- Owner-only roles and ownership changes remain protected by the database guards.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000004',false);
set role authenticated;
do $owner_role_guard$
begin
  begin
    update public.business_members set role='admin'
    where business_id='20000000-0000-4000-8000-000000000001'
      and user_id='10000000-0000-4000-8000-000000000001';
    raise exception 'expected owner demotion rejection';
  exception when insufficient_privilege then
    if sqlerrm <> 'OWNER_MEMBERSHIP_PROTECTED' then raise; end if;
  end;
  begin
    update public.business_members set role='owner'
    where business_id='20000000-0000-4000-8000-000000000001'
      and user_id='10000000-0000-4000-8000-000000000003';
    raise exception 'expected owner promotion rejection';
  exception when insufficient_privilege then
    if sqlerrm <> 'OWNER_MEMBERSHIP_PROTECTED' then raise; end if;
  end;
end
$owner_role_guard$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
set role authenticated;
do $owner_transfer_context$
begin
  if current_user <> 'authenticated' then
    raise exception 'ownership guard test did not assume authenticated role: %', current_user;
  end if;
  if auth.uid() <> '10000000-0000-4000-8000-000000000001'::uuid then
    raise exception 'ownership guard test JWT actor was not set';
  end if;
end
$owner_transfer_context$;
do $owner_transfer_guard$
begin
  begin
    update public.businesses
    set owner_id='10000000-0000-4000-8000-000000000008'
    where id='20000000-0000-4000-8000-000000000001';
    raise exception 'expected direct ownership transfer rejection';
  exception when insufficient_privilege then
    if sqlerrm <> 'BUSINESS_OWNERSHIP_TRANSFER_REQUIRES_ADMIN_WORKFLOW' then raise; end if;
  end;
end
$owner_transfer_guard$;
reset role;

do $audit$
begin
  if not exists (
    select 1 from public.access_audit_log
    where action='ROLE_CHANGED'
      and actor_user_id='10000000-0000-4000-8000-000000000004'
      and target_user_id='10000000-0000-4000-8000-000000000008'
      and role_from='viewer' and role_to='member'
  ) then raise exception 'membership role change audit missing'; end if;
  if not exists (
    select 1 from public.access_audit_log
    where action='ACCESS_REVOKED'
      and actor_user_id='10000000-0000-4000-8000-000000000004'
      and target_user_id='10000000-0000-4000-8000-000000000008'
      and role_from='member'
  ) then raise exception 'membership revocation audit missing'; end if;
end
$audit$;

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

-- Active-business listing and subscription reads remain available before archival.
set role anon;
do $active_public_listing$
declare v_count integer;
begin
  select count(*) into v_count from public.listings
  where id='30000000-0000-4000-8000-000000000001';
  if v_count <> 1 then raise exception 'public cannot read an active published business listing'; end if;
end
$active_public_listing$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
set role authenticated;
do $active_owner_subscription$
declare v_count integer;
begin
  select count(*) into v_count from public.platform_service_subscriptions
  where id='60000000-0000-4000-8000-000000000001';
  if v_count <> 1 then raise exception 'owner cannot read subscription for active business'; end if;
end
$active_owner_subscription$;
reset role;

-- An administrator who is not the registered owner cannot archive the business.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000004',false);
set role authenticated;
do $admin_archive_denied$
declare v_archived boolean;
begin
  select public.archive_business('20000000-0000-4000-8000-000000000001') into v_archived;
  if v_archived is distinct from false then
    raise exception 'non-owner administrator archived a business';
  end if;
end
$admin_archive_denied$;
reset role;

-- The owner may archive an active business through the self-service path.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
set role authenticated;
do $owner_archive$
declare v_archived boolean;
begin
  select public.archive_business('20000000-0000-4000-8000-000000000001') into v_archived;
  if v_archived is distinct from true then
    raise exception 'owner cannot archive an active business through the atomic lifecycle function';
  end if;
  select public.archive_business('20000000-0000-4000-8000-000000000001') into v_archived;
  if v_archived is distinct from false then
    raise exception 'repeated archive request must be idempotently rejected';
  end if;
end
$owner_archive$;
reset role;

-- Archived businesses lose all team-administration RLS scope, including for owners/admins.
insert into public.business_members(business_id,user_id,role)
values('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000009','member');

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000004',false);
set role authenticated;
do $archived_admin_denied$
declare v_count integer;
begin
  update public.business_members set role='viewer'
  where business_id='20000000-0000-4000-8000-000000000001'
    and user_id='10000000-0000-4000-8000-000000000009';
  get diagnostics v_count = row_count;
  if v_count <> 0 then raise exception 'administrator changed membership of archived business'; end if;

  delete from public.business_members
  where business_id='20000000-0000-4000-8000-000000000001'
    and user_id='10000000-0000-4000-8000-000000000009';
  get diagnostics v_count = row_count;
  if v_count <> 0 then raise exception 'administrator revoked membership of archived business'; end if;
end
$archived_admin_denied$;
reset role;

-- Archived businesses lose operational scope, direct mutation paths and public portfolio access.
do $archived_scope$
begin
  if exists (select 1 from private.user_managed_business_ids()
    where user_managed_business_ids='20000000-0000-4000-8000-000000000001') then
    raise exception 'archived business remains in operational manager scope';
  end if;
  if exists (select 1 from private.user_administered_business_ids()
    where user_administered_business_ids='20000000-0000-4000-8000-000000000001') then
    raise exception 'archived business remains in team-administration scope';
  end if;
  if has_table_privilege('authenticated','public.business_promotions','INSERT')
     or has_table_privilege('authenticated','public.business_promotions','UPDATE')
     or has_table_privilege('authenticated','public.business_promotions','DELETE') then
    raise exception 'authenticated retains direct advertising DML privileges';
  end if;
end
$archived_scope$;

insert into public.platform_members(user_id,active,role)
values('10000000-0000-4000-8000-000000000005',true,'super_admin');

-- Archived business records are hidden from owners and ordinary members, but remain
-- available to active Super Admins for operational review.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
set role authenticated;
do $owner_archived_reads$
declare v_count integer;
begin
  select count(*) into v_count from public.listings
  where id='30000000-0000-4000-8000-000000000001';
  if v_count <> 0 then raise exception 'owner can still read archived business listing'; end if;
  select count(*) into v_count from public.platform_service_subscriptions
  where id='60000000-0000-4000-8000-000000000001';
  if v_count <> 0 then raise exception 'owner can still read archived business subscription'; end if;
end
$owner_archived_reads$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000004',false);
set role authenticated;
do $admin_archived_reads$
declare v_count integer;
begin
  select count(*) into v_count from public.listings
  where id='30000000-0000-4000-8000-000000000001';
  if v_count <> 0 then raise exception 'business admin can still read archived business listing'; end if;
  select count(*) into v_count from public.platform_service_subscriptions
  where id='60000000-0000-4000-8000-000000000001';
  if v_count <> 0 then raise exception 'business admin can still read archived business subscription'; end if;
end
$admin_archived_reads$;
reset role;

-- An unrelated authenticated account must not inherit the broad published-listing
-- visibility from the former platform-staff policy. Active public listings remain visible.
do $unrelated_active_business_fixture$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='businesses' and column_name='slug'
  ) then
    execute $sql$
      insert into public.businesses(id,owner_id,archived_at,is_public,slug)
      values('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000008',null,true,'empresa-activa-nao-associada')
    $sql$;
  else
    insert into public.businesses(id,owner_id,archived_at,is_public)
    values('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000008',null,true);
  end if;
end
$unrelated_active_business_fixture$;
insert into public.listings(id,owner_id,business_id,status)
values('30000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000008','20000000-0000-4000-8000-000000000002','PUBLISHED');

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000010',false);
set role authenticated;
do $unrelated_authenticated_listing_visibility$
declare v_archived integer; v_active integer;
begin
  select count(*) into v_archived from public.listings
  where id='30000000-0000-4000-8000-000000000001';
  if v_archived <> 0 then
    raise exception 'unrelated authenticated user can read archived business listing';
  end if;
  select count(*) into v_active from public.listings
  where id='30000000-0000-4000-8000-000000000002';
  if v_active <> 1 then
    raise exception 'unrelated authenticated user cannot read active published listing';
  end if;
end
$unrelated_authenticated_listing_visibility$;
reset role;

set role anon;
do $anon_archived_listing$
declare v_count integer;
begin
  select count(*) into v_count from public.listings
  where id='30000000-0000-4000-8000-000000000001';
  if v_count <> 0 then raise exception 'anonymous user can read archived business listing'; end if;
end
$anon_archived_listing$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000005',false);
set role authenticated;
do $super_admin_archived_reads$
declare v_count integer;
begin
  select count(*) into v_count from public.listings
  where id='30000000-0000-4000-8000-000000000001';
  if v_count <> 1 then raise exception 'Super Admin lost archived listing review access'; end if;
  select count(*) into v_count from public.platform_service_subscriptions
  where id='60000000-0000-4000-8000-000000000001';
  if v_count <> 1 then raise exception 'Super Admin lost archived subscription review access'; end if;
end
$super_admin_archived_reads$;
reset role;

-- Owner cannot reactivate through the table API even though Super Admin restore remains available by RPC.
create policy platform_staff_update_businesses on public.businesses
for update to authenticated
using (exists(select 1 from public.platform_members pm where pm.user_id=(select auth.uid()) and pm.active=true and pm.role='super_admin'))
with check (exists(select 1 from public.platform_members pm where pm.user_id=(select auth.uid()) and pm.active=true and pm.role='super_admin'));

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
set role authenticated;
do $owner_restore_denied$
declare v_count integer;
begin
  update public.businesses set archived_at=null,is_public=true
  where id='20000000-0000-4000-8000-000000000001';
  get diagnostics v_count = row_count;
  if v_count <> 0 then raise exception 'owner directly restored archived business'; end if;

  update public.listings set status='DRAFT'
  where id='30000000-0000-4000-8000-000000000001';
  get diagnostics v_count = row_count;
  if v_count <> 0 then raise exception 'owner modified listing of archived business'; end if;

  delete from public.listings
  where id='30000000-0000-4000-8000-000000000001';
  get diagnostics v_count = row_count;
  if v_count <> 0 then raise exception 'owner deleted listing of archived business'; end if;

  update public.business_portfolio_media set image_url='https://example.test/changed.jpg'
  where id='50000000-0000-4000-8000-000000000001';
  get diagnostics v_count = row_count;
  if v_count <> 0 then raise exception 'owner modified archived business portfolio'; end if;
end
$owner_restore_denied$;
reset role;

-- Super Admin direct table updates are also blocked; the audited SECURITY DEFINER RPC is the only restore path.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000005',false);
set role authenticated;
do $admin_direct_restore_denied$
begin
  begin
    update public.businesses set archived_at=null
    where id='20000000-0000-4000-8000-000000000001';
    raise exception 'expected direct Super Admin restore rejection';
  exception when insufficient_privilege then
    if sqlerrm <> 'BUSINESS_RESTORE_REQUIRES_ADMIN_WORKFLOW' then raise; end if;
  end;
end
$admin_direct_restore_denied$;
reset role;

-- The business remains publicly hidden even if an archived row still has is_public=true.
set role anon;
do $archived_portfolio_hidden$
declare v_count integer;
begin
  select count(*) into v_count from public.business_portfolio_media
  where id='50000000-0000-4000-8000-000000000001';
  if v_count <> 0 then raise exception 'anonymous user can read archived business portfolio'; end if;
end
$archived_portfolio_hidden$;
reset role;
