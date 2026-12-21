-- Read-only production preflight for the B8-T05 service-request lifecycle.
-- SELECT statements only: no migrations, writes, grants, RLS or data mutations.
-- The first B8-T05 migration was ordered immediately after the current remote
-- head (20261219100203); remaining tranche migrations follow in timestamp order.

with expected(version, migration_name) as (
  values
    ('20261219100204','b8_t05_requester_quote_decision'),
    ('20261219110000','b8_t05_assignment_notifications'),
    ('20261219120000','b8_t05_service_request_delivery'),
    ('20261219130000','b8_t05_assignee_execution_start'),
    ('20261219140000','b8_t05_service_request_safe_retries'),
    ('20261219150000','b8_t05_service_quote_validity')
)
select e.version,e.migration_name,m.name as remote_name,(m.version is not null) as recorded_remotely
from expected e
left join supabase_migrations.schema_migrations m on m.version=e.version
order by e.version;

select jsonb_build_object(
  'checked_at',now(),
  'latest_remote_migration',(select jsonb_build_object('version',version,'name',name)
    from supabase_migrations.schema_migrations order by version desc limit 1),
  'expected_functions',jsonb_build_object(
    'assignment_rpc',to_regprocedure('public.admin_assign_service_request(uuid,uuid,text)') is not null,
    'requester_decision_rpc',to_regprocedure('public.respond_to_service_request(uuid,text)') is not null,
    'delivery_completion_rpc',to_regprocedure('public.admin_complete_service_request(uuid,text,text)') is not null,
    'legacy_admin_update_rpc',to_regprocedure('public.admin_update_service_request(uuid,text,numeric,text)') is not null,
    'quote_expiry_admin_rpc',to_regprocedure('public.admin_update_service_request(uuid,text,numeric,text,timestamptz)') is not null
  ),
  'expected_objects',jsonb_build_object(
    'delivery_table',to_regclass('public.service_request_deliveries') is not null,
    'quote_expiry_column',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_requests' and column_name='quote_expires_at'),
    'old_quote_audit_column',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_request_admin_events' and column_name='old_quote_expires_at'),
    'new_quote_audit_column',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_request_admin_events' and column_name='new_quote_expires_at'),
    'delivery_completed_index',exists(select 1 from pg_indexes where schemaname='public' and indexname='service_request_deliveries_completed_at_idx'),
    'quote_expiry_index',exists(select 1 from pg_indexes where schemaname='public' and indexname='service_requests_expiring_quotes_idx')
  ),
  'base_schema_dependencies',jsonb_build_object(
    'service_requests_assigned_to',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_requests' and column_name='assigned_to'),
    'service_requests_requester_user_id',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_requests' and column_name='requester_user_id'),
    'service_requests_requester_business_id',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_requests' and column_name='requester_business_id'),
    'businesses_owner_id',exists(select 1 from information_schema.columns where table_schema='public' and table_name='businesses' and column_name='owner_id'),
    'business_members_role',exists(select 1 from information_schema.columns where table_schema='public' and table_name='business_members' and column_name='role'),
    'status_event_actor_and_status',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_request_status_events' and column_name='actor_user_id')
      and exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_request_status_events' and column_name='to_status'),
    'admin_event_assignment_columns',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_request_admin_events' and column_name='old_assigned_to')
      and exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_request_admin_events' and column_name='new_assigned_to')
  ),
  'service_request_status_trigger',(select jsonb_agg(jsonb_build_object(
      'name',t.tgname,'enabled',t.tgenabled,'definition',pg_get_triggerdef(t.oid))
    order by t.tgname)
    from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='service_requests' and not t.tgisinternal),
  'delivery_table_security',(select jsonb_build_object(
      'rls_enabled',c.relrowsecurity,'force_rls',c.relforcerowsecurity,
      'policies',(select jsonb_agg(jsonb_build_object('name',policyname,'command',cmd,'roles',roles,'using',qual,'check',with_check))
        from pg_policies where schemaname='public' and tablename='service_request_deliveries'),
      'grants',(select jsonb_agg(jsonb_build_object('grantee',grantee,'privilege',privilege_type))
        from information_schema.role_table_grants where table_schema='public' and table_name='service_request_deliveries')
    )
    from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='service_request_deliveries')
) as b8_t05_preflight;

select
  p.oid::regprocedure::text as signature,
  p.prosecdef as security_definer,
  p.proconfig as function_settings,
  position('new.assigned_to is distinct from old.assigned_to' in pg_get_functiondef(p.oid))>0 as assignment_notification_branch,
  position('new.quote_expires_at' in pg_get_functiondef(p.oid))>0 as quote_expiry_notification_branch
from pg_proc p
join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname='capture_service_request_status_event_f372';
