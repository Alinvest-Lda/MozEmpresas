-- The Supabase-managed roles.
do $$ declare r text; begin
  foreach r in array array['anon','authenticated','service_role','supabase_admin','authenticator','supabase_auth_admin'] loop
    if not exists(select 1 from pg_roles where rolname=r) then execute format('create role %I nologin%s',r,case when r='service_role' then ' bypassrls' else '' end); end if;
  end loop;
end $$;
