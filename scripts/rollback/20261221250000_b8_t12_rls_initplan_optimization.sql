-- Rollback for 20261221250000_b8_t12_rls_initplan_optimization.sql.
-- Restores the original auth.uid() expressions for the same twelve policies.
do $rollback$
declare
  p record;
  v_using text;
  v_check text;
  v_roles text;
  v_sql text;
begin
  for p in
    select schemaname,tablename,policyname,cmd,roles,qual,with_check
    from pg_policies
    where schemaname='public'
      and policyname in (
        'business_contact_interactions_manager_insert',
        'business_contact_interactions_team_read',
        'business_contacts_manager_insert',
        'business_contacts_manager_update',
        'business_contacts_team_read',
        'professional_connections_cancel',
        'professional_connections_read_participant',
        'professional_connections_respond',
        'professional_contact_notes_owner',
        'professional_profiles_insert_own',
        'professional_profiles_read',
        'professional_profiles_update_own'
      )
  loop
    v_using := case when p.qual is null then null
      else replace(p.qual,'( SELECT auth.uid() AS uid)','auth.uid()') end;
    v_check := case when p.with_check is null then null
      else replace(p.with_check,'( SELECT auth.uid() AS uid)','auth.uid()') end;
    select string_agg(quote_ident(role_name),', ' order by role_name)
      into v_roles from unnest(p.roles) as role_name;
    execute format('drop policy %I on %I.%I',p.policyname,p.schemaname,p.tablename);
    v_sql := format('create policy %I on %I.%I as permissive for %s to %s',
      p.policyname,p.schemaname,p.tablename,p.cmd,v_roles);
    if v_using is not null then v_sql := v_sql || format(' using (%s)',v_using); end if;
    if v_check is not null then v_sql := v_sql || format(' with check (%s)',v_check); end if;
    execute v_sql;
  end loop;
end
$rollback$;
