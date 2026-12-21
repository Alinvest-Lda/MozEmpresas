-- E2E assertions for account-bound partner access claims.
begin;
set local role authenticated;

-- Successful claim binds the invitee only to the invited account.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
do $valid_claim$
declare v_result boolean; v_account uuid; v_role text; v_status text; v_user uuid;
begin
  v_result:=public.partner_access_claim(repeat('a',64),'20000000-0000-4000-8000-000000000001');
  if v_result is distinct from true then raise exception 'valid account-bound claim did not succeed'; end if;
  select account_id,role into v_account,v_role from public.partner_account_members
  where user_id='20000000-0000-4000-8000-000000000001' and active=true;
  if v_account is distinct from '10000000-0000-4000-8000-000000000001'::uuid or v_role is distinct from 'owner' then
    raise exception 'claim did not bind invitee to the exact invited account';
  end if;
  select status,accepted_user_id into v_status,v_user from private.partner_access_grants where token_hash=repeat('a',64);
  if v_status<>'ACCEPTED' or v_user is distinct from '20000000-0000-4000-8000-000000000001'::uuid then
    raise exception 'successful claim did not consume the invitation atomically';
  end if;
end
$valid_claim$;

-- A consumed token cannot be replayed.
do $replay$
begin
  begin
    perform public.partner_access_claim(repeat('a',64),'20000000-0000-4000-8000-000000000001');
    raise exception 'replayed token unexpectedly succeeded';
  exception when others then
    if sqlerrm<>'INVALID_OR_EXPIRED_ACCESS' then raise; end if;
  end;
end
$replay$;

-- The authenticated identity cannot claim another user's invitation.
do $spoof$
begin
  begin
    perform public.partner_access_claim(repeat('b',64),'20000000-0000-4000-8000-000000000001');
    raise exception 'identity spoof unexpectedly succeeded';
  exception when others then
    if sqlerrm<>'EMAIL_MISMATCH' then
      -- The supplied user id is the current identity; the grant email is deliberately different.
      raise;
    end if;
  end;
end
$spoof$;

-- An invite with a different email is rejected and remains pending.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
do $email_mismatch$
begin
  begin
    perform public.partner_access_claim(repeat('b',64),'20000000-0000-4000-8000-000000000002');
    raise exception 'email-mismatched invitation unexpectedly succeeded';
  exception when others then
    if sqlerrm<>'EMAIL_MISMATCH' then raise; end if;
  end;
  if (select status from private.partner_access_grants where token_hash=repeat('b',64))<>'PENDING' then
    raise exception 'email mismatch consumed the invitation';
  end if;
end
$email_mismatch$;

-- Existing active partner membership prevents reassignment to a second account.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',true);
do $already_member$
begin
  begin
    perform public.partner_access_claim(repeat('c',64),'20000000-0000-4000-8000-000000000003');
    raise exception 'already-assigned user unexpectedly claimed a second account';
  exception when others then
    if sqlerrm<>'PARTNER_USER_ALREADY_ASSIGNED' then raise; end if;
  end;
  if (select status from private.partner_access_grants where token_hash=repeat('c',64))<>'PENDING' then
    raise exception 'already-assigned user consumed invitation';
  end if;
end
$already_member$;

-- A second active member cannot be added to an already assigned partner account.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000008',true);
do $account_occupied$
begin
  begin
    perform public.partner_access_claim(repeat('e',64),'20000000-0000-4000-8000-000000000008');
    raise exception 'already-assigned partner account unexpectedly accepted a second member';
  exception when others then
    if sqlerrm<>'PARTNER_ACCOUNT_ALREADY_ASSIGNED' then raise; end if;
  end;
  if (select status from private.partner_access_grants where token_hash=repeat('e',64))<>'PENDING' then
    raise exception 'occupied account consumed invitation';
  end if;
  if exists(select 1 from public.profiles where id='20000000-0000-4000-8000-000000000008') then
    raise exception 'failed claim left a profile mutation behind';
  end if;
end
$account_occupied$;

-- Disabled portals, inactive profiles and expired invitations fail closed.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000004',true);
do $disabled$
begin
  begin
    perform public.partner_access_claim(repeat('d',64),'20000000-0000-4000-8000-000000000004');
    raise exception 'disabled partner portal unexpectedly accepted claim';
  exception when others then
    if sqlerrm<>'PARTNER_PORTAL_DISABLED_OR_UNAVAILABLE' then raise; end if;
  end;
  if (select status from private.partner_access_grants where token_hash=repeat('d',64))<>'PENDING' then
    raise exception 'disabled portal consumed invitation';
  end if;
end
$disabled$;

select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000006',true);
do $inactive$
begin
  begin
    perform public.partner_access_claim(repeat('f',64),'20000000-0000-4000-8000-000000000006');
    raise exception 'inactive profile unexpectedly accepted claim';
  exception when others then
    if sqlerrm<>'PARTNER_PROFILE_INACTIVE' then raise; end if;
  end;
end
$inactive$;

select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000007',true);
do $expired$
begin
  begin
    perform public.partner_access_claim(repeat('7',64),'20000000-0000-4000-8000-000000000007');
    raise exception 'expired invitation unexpectedly succeeded';
  exception when others then
    if sqlerrm<>'INVALID_OR_EXPIRED_ACCESS' then raise; end if;
  end;
end
$expired$;

reset role;

do $acl$
begin
  if has_function_privilege('anon','public.partner_access_claim(text,uuid)','EXECUTE')
     or has_function_privilege('public','public.partner_access_claim(text,uuid)','EXECUTE') then
    raise exception 'partner_access_claim is exposed to anon or PUBLIC';
  end if;
  if not has_function_privilege('authenticated','public.partner_access_claim(text,uuid)','EXECUTE') then
    raise exception 'authenticated role cannot execute partner_access_claim';
  end if;
end
$acl$;
rollback;
