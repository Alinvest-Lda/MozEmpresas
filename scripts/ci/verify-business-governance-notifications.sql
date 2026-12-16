-- Run as the fixture owner. RPCs still evaluate auth.uid() and Super Admin membership.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000003',false);

select public.admin_transfer_business_ownership(
 '20000000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000002',
 'Transferência validada pelo processo administrativo'
);
select public.admin_set_business_visibility(
 '20000000-0000-4000-8000-000000000001',
 false,
 'Actualização de visibilidade para teste integrado'
);
select public.admin_archive_business(
 '20000000-0000-4000-8000-000000000001',
 'Arquivo solicitado no teste integrado'
);
select public.admin_restore_business(
 '20000000-0000-4000-8000-000000000001',
 'Restauro solicitado no teste integrado'
);

do $verify$
declare
  v_old_owner_count integer;
  v_new_owner_count integer;
  v_total_count integer;
  v_audit_count integer;
  v_business public.businesses;
begin
  select count(*) into v_old_owner_count from public.notifications
  where user_id='10000000-0000-4000-8000-000000000001'
    and type='BUSINESS_GOVERNANCE'
    and resource_id='20000000-0000-4000-8000-000000000001';
  select count(*) into v_new_owner_count from public.notifications
  where user_id='10000000-0000-4000-8000-000000000002'
    and type='BUSINESS_GOVERNANCE'
    and resource_id='20000000-0000-4000-8000-000000000001';
  select count(*) into v_total_count from public.notifications
  where type='BUSINESS_GOVERNANCE'
    and resource_id='20000000-0000-4000-8000-000000000001';
  select count(*) into v_audit_count from public.business_admin_audit_log
  where business_id='20000000-0000-4000-8000-000000000001';
  select * into v_business from public.businesses
  where id='20000000-0000-4000-8000-000000000001';

  if v_old_owner_count <> 1 then
    raise exception 'Expected one notification for the former owner; got %', v_old_owner_count;
  end if;
  if v_new_owner_count <> 4 then
    raise exception 'Expected four notifications for the current owner; got %', v_new_owner_count;
  end if;
  if v_total_count <> 5 then
    raise exception 'Expected five recipient notifications; got %', v_total_count;
  end if;
  if v_audit_count <> 4 then
    raise exception 'Expected four immutable governance audit events; got %', v_audit_count;
  end if;
  if v_business.owner_id <> '10000000-0000-4000-8000-000000000002'
     or v_business.is_public is distinct from false
     or v_business.archived_at is not null then
    raise exception 'Final business state does not match transfer, visibility and restore lifecycle';
  end if;
  if exists (
    select 1 from public.notifications
    where type='BUSINESS_GOVERNANCE'
      and (body ilike '%Transferência validada%' or body ilike '%teste integrado%' or body ilike '%Arquivo solicitado%')
  ) then
    raise exception 'Private administrative reason leaked into an owner notification';
  end if;
  if exists (
    select 1 from public.notifications
    where type='BUSINESS_GOVERNANCE'
      and (resource_type <> 'BUSINESS' or resource_id <> '20000000-0000-4000-8000-000000000001')
  ) then
    raise exception 'Governance notification resource reference is invalid';
  end if;
end;
$verify$;
