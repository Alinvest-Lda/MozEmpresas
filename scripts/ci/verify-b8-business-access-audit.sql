-- Run direct client attempts as authenticated. Each forbidden mutation must fail.
set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',false);
do $test$
begin
  begin
    update public.businesses set owner_id='20000000-0000-4000-8000-000000000002'
    where id='10000000-0000-4000-8000-000000000001';
    raise exception 'Direct business ownership transfer unexpectedly succeeded';
  exception when others then
    if sqlerrm='Direct business ownership transfer unexpectedly succeeded' then raise; end if;
  end;
  begin
    update public.listings set owner_id='20000000-0000-4000-8000-000000000002'
    where id='30000000-0000-4000-8000-000000000001';
    raise exception 'Direct listing ownership transfer unexpectedly succeeded';
  exception when others then
    if sqlerrm='Direct listing ownership transfer unexpectedly succeeded' then raise; end if;
  end;
  begin
    update public.business_members set role='owner'
    where business_id='10000000-0000-4000-8000-000000000001' and user_id='20000000-0000-4000-8000-000000000005';
    raise exception 'Privilege escalation to owner unexpectedly succeeded';
  exception when others then
    if sqlerrm='Privilege escalation to owner unexpectedly succeeded' then raise; end if;
  end;
  begin
    update public.business_members set user_id='20000000-0000-4000-8000-000000000006'
    where business_id='10000000-0000-4000-8000-000000000001' and user_id='20000000-0000-4000-8000-000000000005';
    raise exception 'Membership identity mutation unexpectedly succeeded';
  exception when others then
    if sqlerrm='Membership identity mutation unexpectedly succeeded' then raise; end if;
  end;
  begin
    delete from public.business_members
    where business_id='10000000-0000-4000-8000-000000000001' and user_id='20000000-0000-4000-8000-000000000001';
    raise exception 'Owner membership deletion unexpectedly succeeded';
  exception when others then
    if sqlerrm='Owner membership deletion unexpectedly succeeded' then raise; end if;
  end;
  begin
    insert into public.business_invitations(business_id,email,role,invited_by,token_hash)
    values('10000000-0000-4000-8000-000000000001','new-owner@example.org','owner','20000000-0000-4000-8000-000000000002',repeat('a',64));
    raise exception 'Owner invitation unexpectedly succeeded';
  exception when others then
    if sqlerrm='Owner invitation unexpectedly succeeded' then raise; end if;
  end;
end;
$test$;

update public.business_members set role='viewer'
where business_id='10000000-0000-4000-8000-000000000001' and user_id='20000000-0000-4000-8000-000000000005';
delete from public.business_members
where business_id='10000000-0000-4000-8000-000000000001' and user_id='20000000-0000-4000-8000-000000000005';
insert into public.business_invitations(business_id,email,role,invited_by,token_hash)
values('10000000-0000-4000-8000-000000000001','member@example.org','member','20000000-0000-4000-8000-000000000002',repeat('b',64));
reset role;

do $audit$
begin
  if (select count(*) from public.access_audit_log where action='ROLE_CHANGED' and target_user_id='20000000-0000-4000-8000-000000000005')<>1 then
    raise exception 'Role change was not transactionally audited';
  end if;
  if (select count(*) from public.access_audit_log where action='ACCESS_REVOKED' and target_user_id='20000000-0000-4000-8000-000000000005')<>1 then
    raise exception 'Membership revocation was not transactionally audited';
  end if;
  if (select count(*) from public.access_audit_log where action='INVITE_SENT' and role_to='member')<>1 then
    raise exception 'Invitation creation was not transactionally audited';
  end if;
end;
$audit$;

-- A SECURITY DEFINER ownership-transfer path may replace an owner only when
-- the verified JWT actor is an active Super Admin.
set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);
select public.test_owner_transfer_b8();
reset role;
do $owner$
begin
  if not exists(select 1 from public.business_members where business_id='10000000-0000-4000-8000-000000000001' and user_id='20000000-0000-4000-8000-000000000003' and role='owner') then
    raise exception 'Super Admin ownership transfer path was blocked';
  end if;
  if not exists(select 1 from public.businesses where id='10000000-0000-4000-8000-000000000001' and owner_id='20000000-0000-4000-8000-000000000003') then
    raise exception 'Super Admin business owner transfer was blocked';
  end if;
end;
$owner$;
