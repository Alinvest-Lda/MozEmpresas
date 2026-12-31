-- One line per privilege of the public API roles, prefixed by the object.
select x from (
  select p.oid::regprocedure::text||' | '||r||' EXECUTE' as x from pg_proc p cross join unnest(array['anon','authenticated']) r
  where p.pronamespace='public'::regnamespace and has_function_privilege(r,p.oid,'EXECUTE')
  union all
  select c.oid::regclass::text||' | '||r||' '||k from pg_class c cross join unnest(array['anon','authenticated']) r cross join unnest(array['SELECT','INSERT','UPDATE','DELETE']) k
  where c.relnamespace='public'::regnamespace and c.relkind in ('r','v','p') and has_table_privilege(r,c.oid,k)
  union all
  select p.oid::regprocedure::text||' | exists' from pg_proc p where p.pronamespace='public'::regnamespace
  union all
  select c.oid::regclass::text||' | exists' from pg_class c where c.relnamespace='public'::regnamespace and c.relkind in ('r','v','p')
) z order by x collate "C";
