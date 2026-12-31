-- 20261224070000 removed partner_accounts.portal_enabled, but two functions still
-- read it. The first decides opportunity visibility, so every signed-in read of
-- opportunities would fail; the second would block partner campaign and payment
-- updates. External memberships are already inactive, so dropping the condition
-- opens nothing.
begin;
do $block$
declare
  v_function record;
  v_definition text;
begin
  for v_function in
    select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname in ('public','private') and p.prokind='f' and p.prosrc ~* '\mportal_enabled\M'
  loop
    v_definition:=regexp_replace(pg_get_functiondef(v_function.oid),'\s+and\s+a\.portal_enabled\s*=\s*true\M','','gi');
    if v_definition ~* '\mportal_enabled\M' then
      raise exception 'PORTAL_FLAG_STILL_READ: %',v_function.oid::regprocedure;
    end if;
    execute v_definition;
  end loop;
end;
$block$;
commit;
