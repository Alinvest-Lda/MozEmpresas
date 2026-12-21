-- Read-only production preflight for the B8-T05 service-request lifecycle.
-- SELECT statements only. Run before any migration; do not proceed on failed checks.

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
from expected e left join supabase_migrations.schema_migrations m on m.version=e.version
order by e.version;

-- B8-T05 must precede B6 in the integrated release sequence.
select count(*)=0 as b6_not_applied_before_b8_t05
from supabase_migrations.schema_migrations
where version in (
 '20261221100000','20261221105000','20261221120000','20261221130000',
 '20261221140000','20261221150000','20261221160000','20261221170000',
 '20261221180000','20261221190000','20261221200000','20261221210000','20261221220000'
);

select jsonb_build_object(
 'latest_remote_migration',(select jsonb_build_object('version',version,'name',name) from supabase_migrations.schema_migrations order by version desc limit 1),
 'expected_functions',jsonb_build_object(
   'assignment_rpc',to_regprocedure('public.admin_assign_service_request(uuid,uuid,text)') is not null,
   'requester_decision_rpc',to_regprocedure('public.respond_to_service_request(uuid,text)') is null,
   'delivery_completion_rpc',to_regprocedure('public.admin_complete_service_request(uuid,text,text)') is null,
   'legacy_admin_update_rpc',to_regprocedure('public.admin_update_service_request(uuid,text,numeric,text)') is not null,
   'quote_expiry_admin_rpc',to_regprocedure('public.admin_update_service_request(uuid,text,numeric,text,timestamptz)') is null
 ),
 'expected_objects_absent',jsonb_build_object(
   'delivery_table',to_regclass('public.service_request_deliveries') is null,
   'quote_expiry_column',not exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_requests' and column_name='quote_expires_at'),
   'old_quote_audit_column',not exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_request_admin_events' and column_name='old_quote_expires_at'),
   'new_quote_audit_column',not exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_request_admin_events' and column_name='new_quote_expires_at')
 ),
 'base_schema_dependencies',jsonb_build_object(
   'assigned_to',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_requests' and column_name='assigned_to'),
   'requester_user_id',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_requests' and column_name='requester_user_id'),
   'requester_business_id',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_requests' and column_name='requester_business_id'),
   'business_owner_id',exists(select 1 from information_schema.columns where table_schema='public' and table_name='businesses' and column_name='owner_id'),
   'business_member_role',exists(select 1 from information_schema.columns where table_schema='public' and table_name='business_members' and column_name='role'),
   'status_event_actor_and_status',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_request_status_events' and column_name='actor_user_id') and exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_request_status_events' and column_name='to_status'),
   'admin_event_assignment_columns',exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_request_admin_events' and column_name='old_assigned_to') and exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_request_admin_events' and column_name='new_assigned_to')
 ),
 'status_trigger',(select jsonb_agg(jsonb_build_object('name',t.tgname,'enabled',t.tgenabled,'definition',pg_get_triggerdef(t.oid)) order by t.tgname)
   from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
   where n.nspname='public' and c.relname='service_requests' and not t.tgisinternal)
) as b8_t05_preflight;
