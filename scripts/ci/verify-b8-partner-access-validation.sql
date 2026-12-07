do $verify$
begin
  if has_function_privilege('anon','public.partner_access_validate(text)','EXECUTE')
     or has_function_privilege('authenticated','public.partner_access_validate(text)','EXECUTE') then
    raise exception 'Partner token validation must not be directly executable by public client roles';
  end if;
  if exists (
    select 1 from pg_proc p
    cross join lateral aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
    where p.oid='public.partner_access_validate(text)'::regprocedure
      and a.grantee=0 and a.privilege_type='EXECUTE'
  ) then
    raise exception 'Partner token validation must not be executable by PUBLIC';
  end if;
  if not has_function_privilege('service_role','public.partner_access_validate(text)','EXECUTE') then
    raise exception 'Server service role must retain partner token validation access';
  end if;
end;
$verify$;

set role service_role;
do $runtime$
declare
  v_count integer;
begin
  select count(*) into v_count from public.partner_access_validate(repeat('a',64));
  if v_count <> 1 then raise exception 'Valid partner invite did not resolve'; end if;
  select count(*) into v_count from public.partner_access_validate(repeat('b',64));
  if v_count <> 0 then raise exception 'Unknown partner token unexpectedly resolved'; end if;
  select count(*) into v_count from public.partner_access_validate(repeat('c',64));
  if v_count <> 0 then raise exception 'Expired partner token unexpectedly resolved'; end if;
end;
$runtime$;
reset role;

do $expiry$
begin
  if not exists(select 1 from private.partner_access_grants where token_hash=repeat('c',64) and status='EXPIRED') then
    raise exception 'Expired partner invite was not transitioned to EXPIRED';
  end if;
end;
$expiry$;
