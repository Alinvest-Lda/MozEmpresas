-- Read-only production preflight for the B8-T05 service-request lifecycle.
-- SELECT statements only: no migrations, writes, grants, RLS or data mutations.

with expected(version, migration_name) as (
  values
    ('20261219100000','b8_t05_requester_quote_decision'),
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

select
  to_regprocedure('public.admin_assign_service_request(uuid,uuid,text)') is not null as assignment_rpc_exists,
  to_regprocedure('public.respond_to_service_request(uuid,text)') is not null as requester_decision_rpc_exists,
  to_regprocedure('public.admin_complete_service_request(uuid,text,text)') is not null as delivery_completion_rpc_exists,
  to_regprocedure('public.admin_update_service_request(uuid,text,numeric,text)') is not null as legacy_admin_update_rpc_exists,
  to_regprocedure('public.admin_update_service_request(uuid,text,numeric,text,timestamptz)') is not null as quote_expiry_admin_rpc_exists,
  to_regclass('public.service_request_deliveries') is not null as delivery_table_exists,
  exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_requests' and column_name='quote_expires_at') as quote_expiry_column_exists,
  exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_request_admin_events' and column_name='old_quote_expires_at') as quote_audit_column_exists,
  exists(select 1 from pg_indexes where schemaname='public' and indexname='service_request_deliveries_completed_at_idx') as delivery_index_exists,
  exists(select 1 from pg_indexes where schemaname='public' and indexname='service_requests_expiring_quotes_idx') as quote_expiry_index_exists;

select
  p.oid::regprocedure::text as signature,
  p.prosecdef as security_definer,
  position('new.assigned_to is distinct from old.assigned_to' in pg_get_functiondef(p.oid))>0 as assignment_notification_branch,
  position('new.quote_expires_at' in pg_get_functiondef(p.oid))>0 as quote_expiry_notification_branch
from pg_proc p
join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname='capture_service_request_status_event_f372';
