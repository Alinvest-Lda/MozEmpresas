\set ON_ERROR_STOP on

-- Owner creates one invitation; trigger and RPC audit share the same transaction.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claim.email','owner@example.test',true);
set local role authenticated;
select public.create_business_invitation(
 '20000000-0000-4000-8000-000000000001',
 'invitee@example.test',
 'operator',
 repeat('a',64)
);
reset role;

set local role authenticated;
do $duplicate$
begin
  begin
    perform public.create_business_invitation(
      '20000000-0000-4000-8000-000000000001',
      'INVITEE@example.test',
      'member',
      repeat('b',64)
    );
    raise exception 'expected duplicate invitation rejection';
  exception when sqlstate '23505' then
    if sqlerrm <> 'BUSINESS_INVITATION_ALREADY_PENDING' then raise; end if;
  end;
end
$duplicate$;
reset role;

-- Non-owner/non-admin cannot create invitations.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000003',true);
set local role authenticated;
do $forbidden$
begin
  begin
    perform public.create_business_invitation(
      '20000000-0000-4000-8000-000000000001',
      'other@example.test',
      'member',
      repeat('c',64)
    );
    raise exception 'expected permission rejection';
  exception when insufficient_privilege then
    if sqlerrm <> 'FORBIDDEN' then raise; end if;
  end;
end
$forbidden$;
reset role;

-- Suspended normal accounts and partner accounts cannot use the invitation RPCs directly.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000006',true);
select set_config('request.jwt.claim.email','suspended@example.test',true);
set local role authenticated;
do $suspended$
begin
  begin
    perform public.create_business_invitation(
      '20000000-0000-4000-8000-000000000001',
      'suspended-invite@example.test',
      'member',
      repeat('f',64)
    );
    raise exception 'expected suspended account rejection';
  exception when insufficient_privilege then
    if sqlerrm <> 'ACCOUNT_NOT_ELIGIBLE' then raise; end if;
  end;
end
$suspended$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000007',true);
select set_config('request.jwt.claim.email','partner@example.test',true);
select set_config('request.jwt.claim.partner','true',true);
set local role authenticated;
do $partner$
begin
  begin
    perform public.accept_business_invitation(repeat('a',64));
    raise exception 'expected partner account rejection';
  exception when insufficient_privilege then
    if sqlerrm <> 'ACCOUNT_NOT_ELIGIBLE' then raise; end if;
  end;
end
$partner$;
reset role;
select set_config('request.jwt.claim.partner','false',true);

-- An authorised business admin may also create invitations.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000004',true);
select set_config('request.jwt.claim.email','admin@example.test',true);
set local role authenticated;
select public.create_business_invitation(
 '20000000-0000-4000-8000-000000000001',
 'admin-invitee@example.test',
 'viewer',
 repeat('e',64)
);
reset role;

-- Only the owner and an administrator can read invitations for the business.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000004',true);
set local role authenticated;
do $admin_read$
declare v_count integer;
begin
  select count(*) into v_count
  from public.business_invitations
  where business_id='20000000-0000-4000-8000-000000000001'
    and email='admin-invitee@example.test';
  if v_count <> 1 then raise exception 'administrator cannot read business invitations'; end if;
end
$admin_read$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000003',true);
set local role authenticated;
do $non_admin_read$
declare v_count integer;
begin
  select count(*) into v_count
  from public.business_invitations
  where business_id='20000000-0000-4000-8000-000000000001';
  if v_count <> 0 then raise exception 'non-admin can read business invitations'; end if;
end
$non_admin_read$;
reset role;

-- Invitee email mismatch must not create membership or consume the invite.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',true);
select set_config('request.jwt.claim.email','wrong@example.test',true);
set local role authenticated;
do $mismatch$
begin
  begin
    perform public.accept_business_invitation(repeat('a',64));
    raise exception 'expected email mismatch rejection';
  exception when sqlstate '22023' then
    if sqlerrm <> 'INVALID_OR_EXPIRED_BUSINESS_INVITATION' then raise; end if;
  end;
  if exists(select 1 from public.business_members where user_id='10000000-0000-4000-8000-000000000002') then
    raise exception 'email mismatch created membership';
  end if;
  if (select accepted_at from public.business_invitations where token_hash=repeat('a',64)) is not null then
    raise exception 'email mismatch consumed invitation';
  end if;
end
$mismatch$;
reset role;

-- Expired invitations, archived companies and existing memberships are rejected without mutation.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000008',true);
select set_config('request.jwt.claim.email','expired@example.test',true);
set local role authenticated;
do $expired$
begin
  begin
    perform public.accept_business_invitation(repeat('2',64));
    raise exception 'expected expired invitation rejection';
  exception when sqlstate '22023' then
    if sqlerrm <> 'INVALID_OR_EXPIRED_BUSINESS_INVITATION' then raise; end if;
  end;
end
$expired$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000008',true);
select set_config('request.jwt.claim.email','archived@example.test',true);
set local role authenticated;
do $archived$
begin
  begin
    perform public.accept_business_invitation(repeat('1',64));
    raise exception 'expected archived business rejection';
  exception when sqlstate 'P0002' then
    if sqlerrm <> 'BUSINESS_NOT_AVAILABLE' then raise; end if;
  end;
end
$archived$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000008',true);
select set_config('request.jwt.claim.email','duplicate@example.test',true);
set local role authenticated;
do $existing$
begin
  begin
    perform public.accept_business_invitation(repeat('3',64));
    raise exception 'expected existing membership rejection';
  exception when sqlstate '23505' then
    if sqlerrm <> 'ALREADY_BUSINESS_MEMBER' then raise; end if;
  end;
end
$existing$;
reset role;

-- Correct invitee gets the exact invited role and an audit event in the same transaction.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',true);
select set_config('request.jwt.claim.email','invitee@example.test',true);
set local role authenticated;
select public.accept_business_invitation(repeat('a',64));
reset role;
do $accepted$
begin
  if not exists (
    select 1 from public.business_members
    where business_id='20000000-0000-4000-8000-000000000001'
      and user_id='10000000-0000-4000-8000-000000000002'
      and role='operator'
  ) then raise exception 'accepted invite did not create the invited membership'; end if;
  if not exists (
    select 1 from public.business_invitations
    where token_hash=repeat('a',64) and accepted_at is not null
  ) then raise exception 'accepted invite was not consumed'; end if;
  if not exists (
    select 1 from public.access_audit_log
    where action='INVITE_ACCEPTED' and actor_user_id='10000000-0000-4000-8000-000000000002'
      and target_user_id='10000000-0000-4000-8000-000000000002'
  ) then raise exception 'acceptance audit event missing'; end if;
end
$accepted$;

-- Replays are rejected.
set local role authenticated;
do $replay$
begin
  begin
    perform public.accept_business_invitation(repeat('a',64));
    raise exception 'expected replay rejection';
  exception when sqlstate '22023' then
    if sqlerrm <> 'INVALID_OR_EXPIRED_BUSINESS_INVITATION' then raise; end if;
  end;
end
$replay$;
reset role;

-- A failed audit write rolls back both membership creation and invite consumption.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claim.email','owner@example.test',true);
set local role authenticated;
select public.create_business_invitation(
 '20000000-0000-4000-8000-000000000001',
 'rollback@example.test',
 'viewer',
 repeat('d',64)
);
reset role;
create or replace function public.fail_invitation_accept_audit()
returns trigger language plpgsql
set search_path = pg_catalog, public
as $$
begin
  if new.action='INVITE_ACCEPTED' then raise exception 'TEST_AUDIT_FAILURE'; end if;
  return new;
end
$$;
create trigger fail_invitation_accept_audit
before insert on public.access_audit_log
for each row execute function public.fail_invitation_accept_audit();

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000005',true);
select set_config('request.jwt.claim.email','rollback@example.test',true);
set local role authenticated;
do $atomicity$
begin
  begin
    perform public.accept_business_invitation(repeat('d',64));
    raise exception 'expected audit failure';
  exception when others then
    if sqlerrm <> 'TEST_AUDIT_FAILURE' then raise; end if;
  end;
  if exists(select 1 from public.business_members where user_id='10000000-0000-4000-8000-000000000005') then
    raise exception 'membership was not rolled back after audit failure';
  end if;
  if (select accepted_at from public.business_invitations where token_hash=repeat('d',64)) is not null then
    raise exception 'invitation was consumed despite audit failure';
  end if;
end
$atomicity$;
reset role;

-- Direct authenticated writes are no longer available; only the guarded RPCs can mutate invitations.
do $privileges$
begin
  if has_table_privilege('authenticated','public.business_invitations','INSERT') then
    raise exception 'authenticated must not insert invitations directly';
  end if;
  if has_table_privilege('authenticated','public.business_invitations','UPDATE')
     or has_column_privilege('authenticated','public.business_invitations','accepted_at','UPDATE') then
    raise exception 'authenticated must not update invitations directly';
  end if;
  if has_column_privilege('authenticated','public.business_invitations','token_hash','INSERT') then
    raise exception 'authenticated must not insert invitations directly';
  end if;
  if has_function_privilege('authenticated','public.create_business_invitation(uuid,text,text,text)','EXECUTE') is not true then
    raise exception 'authenticated cannot execute create invitation RPC';
  end if;
  if has_function_privilege('authenticated','public.accept_business_invitation(text)','EXECUTE') is not true then
    raise exception 'authenticated cannot execute accept invitation RPC';
  end if;
  if has_function_privilege('anon','public.accept_business_invitation(text)','EXECUTE') then
    raise exception 'anon must not execute accept invitation RPC';
  end if;
end
$privileges$;
