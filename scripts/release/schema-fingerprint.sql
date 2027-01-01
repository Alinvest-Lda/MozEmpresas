-- One line per function, policy, trigger, constraint and column, to compare two databases.
select 'function '||p.oid::regprocedure||' '||md5(pg_get_functiondef(p.oid))||' '||coalesce((select string_agg(a::text,',' order by a::text) from unnest(p.proacl) a),'') from pg_proc p
where p.pronamespace in ('public'::regnamespace,'private'::regnamespace) and p.prokind='f'
union all select 'policy '||schemaname||'.'||tablename||' '||policyname||' '||md5(concat_ws('|',permissive,roles::text,cmd,qual,with_check)) from pg_policies
union all select 'trigger '||t.tgrelid::regclass||' '||md5(pg_get_triggerdef(t.oid)) from pg_trigger t where not t.tgisinternal
union all select 'constraint '||c.conrelid::regclass||' '||c.conname||' '||md5(pg_get_constraintdef(c.oid)) from pg_constraint c where c.connamespace='public'::regnamespace
union all select 'index '||indexname||' '||md5(indexdef) from pg_indexes where schemaname='public'
union all select 'table '||c.oid::regclass||' '||c.relrowsecurity||' '||coalesce((select string_agg(a::text,',' order by a::text) from unnest(c.relacl) a),'') from pg_class c where c.relnamespace='public'::regnamespace and c.relkind in ('r','v','m')
union all select 'column '||a.attrelid::regclass||'.'||a.attname||' '||format_type(a.atttypid,a.atttypmod)||' '||a.attnotnull||' '||coalesce(md5(pg_get_expr(d.adbin,d.adrelid)),'')
  from pg_attribute a join pg_class c on c.oid=a.attrelid left join pg_attrdef d on d.adrelid=a.attrelid and d.adnum=a.attnum
  where c.relnamespace='public'::regnamespace and c.relkind='r' and a.attnum>0 and not a.attisdropped
order by 1;
