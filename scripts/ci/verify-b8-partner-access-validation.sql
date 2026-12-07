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
select * from public.partner_access_validate(repeat('a',64));
select * from public.partner_access_validate(repeat('b',64));
reset role;
