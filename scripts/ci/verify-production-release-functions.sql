-- SQL functions are only checked against the tables when they are created, so a
-- column dropped later breaks them in silence. Recreate each one and roll back.
begin;
do $check$
declare f record; broken text := '';
begin
  for f in select p.oid from pg_proc p join pg_language l on l.oid=p.prolang
    where l.lanname='sql' and p.prokind='f' and p.pronamespace in ('public'::regnamespace,'private'::regnamespace)
      and not exists(select 1 from pg_depend d where d.objid=p.oid and d.deptype='e')
  loop
    begin execute pg_get_functiondef(f.oid);
    exception when others then broken:=broken||format(E'\n%s: %s',f.oid::regprocedure,sqlerrm); end;
  end loop;
  if broken<>'' then raise exception 'BROKEN_SQL_FUNCTIONS:%',broken; end if;
  raise notice 'PRODUCTION_RELEASE_FUNCTIONS_OK';
end $check$;
rollback;
