do $verify$
declare
  v_table oid := 'private.partner_access_grants'::regclass;
  v_rls_enabled boolean;
  v_policy_count integer;
begin
  select c.relrowsecurity into v_rls_enabled
  from pg_class c where c.oid = v_table;
  if v_rls_enabled is distinct from true then
    raise exception 'partner_access_grants must have row-level security enabled';
  end if;

  select count(*) into v_policy_count
  from pg_policies
  where schemaname = 'private'
    and tablename = 'partner_access_grants';
  if v_policy_count <> 0 then
    raise exception 'partner_access_grants must not expose client-facing RLS policies';
  end if;

  if has_table_privilege('anon', v_table, 'SELECT')
     or has_table_privilege('anon', v_table, 'INSERT')
     or has_table_privilege('anon', v_table, 'UPDATE')
     or has_table_privilege('anon', v_table, 'DELETE') then
    raise exception 'anon role must not have direct privileges on partner_access_grants';
  end if;

  if has_table_privilege('authenticated', v_table, 'SELECT')
     or has_table_privilege('authenticated', v_table, 'INSERT')
     or has_table_privilege('authenticated', v_table, 'UPDATE')
     or has_table_privilege('authenticated', v_table, 'DELETE') then
    raise exception 'authenticated role must not have direct privileges on partner_access_grants';
  end if;
end;
$verify$;
