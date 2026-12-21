-- Read-only postflight for the B8-T05 service-request lifecycle.
-- Expected only after all six B8-T05 migrations complete successfully.

with expected(version) as (
 values ('20261219100204'),('20261219110000'),('20261219120000'),
        ('20261219130000'),('20261219140000'),('20261219150000')
)
select e.version, m.version is not null as recorded_remotely
from expected e left join supabase_migrations.schema_migrations m on m.version=e.version
order by e.version;

select jsonb_build_object(
 'latest_remote_migration',(select jsonb_build_object('version',version,'name',name) from supabase_migrations.schema_migrations order by version desc limit 1),
 'functions',jsonb_build_object(
  'requester_decision_rpc',to_regprocedure('public.respond_to_service_request(uuid,text)') is not null,
  'delivery_completion_rpc',to_regprocedure('public.admin_complete_service_request(uuid,text,text)') is not null,
  'legacy_admin_update_rpc_removed',to_regprocedure('public.admin_update_service_request(uuid,text,numeric,text)') is null,
  'quote_expiry_admin_rpc',to_regprocedure('public.admin_update_service_request(uuid,text,numeric,text,timestamptz)') is not null
 ),
 'objects',jsonb_build_object(
  'delivery_table',to_regclass('public.service_request_deliveries') is not null,
  'quote_expiry_column',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_requests' and column_name='quote_expires_at'),
  'old_quote_audit_column',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_request_admin_events' and column_name='old_quote_expires_at'),
  'new_quote_audit_column',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_request_admin_events' and column_name='new_quote_expires_at'),
  'delivery_completed_index',exists(select 1 from pg_indexes where schemaname='public' and indexname='service_request_deliveries_completed_at_idx'),
  'quote_expiry_index',exists(select 1 from pg_indexes where schemaname='public' and indexname='service_requests_expiring_quotes_idx')
 ),
 'delivery_security',(select jsonb_build_object(
  'rls_enabled',c.relrowsecurity,
  'policy_count',(select count(*) from pg_policies where schemaname='public' and tablename='service_request_deliveries'),
  'authenticated_select_grant',has_table_privilege('authenticated','public.service_request_deliveries','select'),
  'authenticated_insert_denied',not has_table_privilege('authenticated','public.service_request_deliveries','insert'),
  'anon_select_denied',not has_table_privilege('anon','public.service_request_deliveries','select')
 ) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname='service_request_deliveries'),
 'status_trigger',(select pg_get_functiondef(p.oid) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname='capture_service_request_status_event_f372' limit 1)
) as b8_t05_postflight;
