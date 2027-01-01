-- 20261224070000 removed partner_accounts.portal_enabled, but older functions
-- still referenced the retired flag. Remove both the membership predicate and
-- the F3.64 back-office projection while preserving remaining authorisation.
begin;
do $block$
declare
  v_function record;
  v_definition text;
begin
  for v_function in
    select p.oid
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'private')
      and p.prokind = 'f'
      and p.prosrc ~* '\mportal_enabled\M'
  loop
    v_definition := pg_get_functiondef(v_function.oid);
    -- Retired portal membership predicate.
    v_definition := regexp_replace(
      v_definition,
      '\s+and\s+a\.portal_enabled\s*=\s*true\M',
      '',
      'gi'
    );
    -- Retired column in SELECT and JSON projections.
    v_definition := regexp_replace(
      v_definition,
      ',\s*a\.portal_enabled\M',
      '',
      'gi'
    );
    v_definition := regexp_replace(
      v_definition,
      ',\s*''portal_enabled''\s*,\s*portal_enabled\M',
      '',
      'gi'
    );

    if v_definition ~* '\mportal_enabled\M' then
      raise exception 'PORTAL_FLAG_STILL_READ: %', v_function.oid::regprocedure;
    end if;

    execute v_definition;
  end loop;
end;
$block$;
commit;
