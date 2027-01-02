-- Align partner execution, performance and action-history controls with granular back-office RBAC.
-- These pages are already gated by partners.manage in the application. The legacy
-- F3.62-F3.66 routines still required super_admin, making the authorised staff UI fail.
begin;

do $rbac$
declare
  v_signature regprocedure;
  v_definition text;
  v_name text;
begin
  foreach v_name in array array[
    'public.admin_update_partner_contract_renewal_f363(uuid,text,date,uuid,text)',
    'public.admin_partner_execution_renewal_dashboard_f362()',
    'public.admin_partner_relationship_performance_f364()',
    'public.admin_partner_relationship_action_dashboard_f365()'
  ] loop
    v_signature := to_regprocedure(v_name);
    if v_signature is null then
      raise exception 'PARTNER_BACKOFFICE_RPC_MISSING: %', v_name;
    end if;
    v_definition := pg_get_functiondef(v_signature);
    -- Accept functions already aligned by earlier migrations; rewrite only legacy guards.
    if v_name = 'public.admin_update_partner_contract_renewal_f363(uuid,text,date,uuid,text)'
       and v_definition ~* 'has_platform_permission[[:space:]]*[(][[:space:]]*''partners[.]contracts[.]manage''[[:space:]]*[)]' then
      -- Contract renewal is intentionally protected by the narrower contract permission.
      null;
    elsif v_name = 'public.admin_partner_relationship_performance_f364()'
       and v_definition ~* 'has_platform_permission[[:space:]]*[(][[:space:]]*''partners[.]view''[[:space:]]*[)]' then
      -- Performance dashboard is read-only and must retain view-only access.
      null;
    elsif v_definition ~* 'has_platform_permission[[:space:]]*[(][[:space:]]*''partners[.]manage''[[:space:]]*[)]' then
      null;
    elsif v_definition ~* 'is_super_admin[[:space:]]*[(][[:space:]]*[)]' then
      v_definition := regexp_replace(
        v_definition,
        'is_super_admin[[:space:]]*[(][[:space:]]*[)]',
        'public.has_platform_permission(''partners.manage'')',
        'gi'
      );
    else
      raise exception 'PARTNER_BACKOFFICE_RBAC_UNRECOGNISED_GUARD: %; definition=%', v_name, left(v_definition, 1200);
    end if;

    -- F3.64 predates retirement of the external portal and still selects the
    -- removed portal_enabled column. Remove both stale references before execution.
    if v_name = 'public.admin_partner_relationship_performance_f364()' then
      v_definition := replace(v_definition, ',a.portal_enabled', '');
      v_definition := replace(v_definition, '''portal_enabled'',portal_enabled,', '');
      if position('portal_enabled' in v_definition) > 0 then
        raise exception 'PARTNER_BACKOFFICE_STALE_PORTAL_COLUMN: %', v_name;
      end if;
    end if;
    execute v_definition;
  end loop;
end
$rbac$;

-- Action plans and their append-only history must be available to the same
-- authorised internal partner-management role, never to external partner users.
drop policy if exists partner_rel_action_superadmin_manage on public.partner_relationship_action_plans;
drop policy if exists partner_rel_action_backoffice_manage on public.partner_relationship_action_plans;
create policy partner_rel_action_backoffice_manage
  on public.partner_relationship_action_plans for all to authenticated
  using ((select public.has_platform_permission('partners.manage')))
  with check ((select public.has_platform_permission('partners.manage')));

drop policy if exists partner_rel_action_history_superadmin_read on public.partner_relationship_action_history;
drop policy if exists partner_rel_action_history_superadmin_insert on public.partner_relationship_action_history;
drop policy if exists partner_rel_action_history_backoffice_read on public.partner_relationship_action_history;
drop policy if exists partner_rel_action_history_backoffice_insert on public.partner_relationship_action_history;
create policy partner_rel_action_history_backoffice_read
  on public.partner_relationship_action_history for select to authenticated
  using ((select public.has_platform_permission('partners.manage')));
create policy partner_rel_action_history_backoffice_insert
  on public.partner_relationship_action_history for insert to authenticated
  with check ((select public.has_platform_permission('partners.manage')));

\n-- These dashboards expose only the rows covered by their explicit permission
-- guards. SECURITY DEFINER avoids unrelated table RLS/grant boundaries narrowing
-- the read-only projections; search_path remains pinned in each function.
alter function public.admin_partner_execution_renewal_dashboard_f362() security definer;
alter function public.admin_partner_relationship_performance_f364() security definer;
alter function public.admin_partner_relationship_action_dashboard_f365() security definer;

commit;\n