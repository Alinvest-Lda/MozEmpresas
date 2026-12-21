-- Read-only postflight for the B8-T05 service-request lifecycle.
-- Expected only after all six B8-T05 migrations complete successfully.
\set ON_ERROR_STOP on
begin read only;

do $b8_t05_postflight$
declare
  v_missing text[];
  v_policy text;
  v_trigger_def text;
begin
  with expected(version) as (
    values ('20261219100204'),('20261219110000'),('20261219120000'),
           ('20261219130000'),('20261219140000'),('20261219150000')
  )
  select array_agg(e.version order by e.version) into v_missing
  from expected e
  where not exists(select 1 from supabase_migrations.schema_migrations m where m.version=e.version);
  if coalesce(cardinality(v_missing),0)>0 then
    raise exception 'B8_T05_POSTFLIGHT: migration versions missing: %',array_to_string(v_missing,',');
  end if;

  if to_regprocedure('public.respond_to_service_request(uuid,text)') is null
     or to_regprocedure('public.admin_complete_service_request(uuid,text,text)') is null
     or to_regprocedure('public.admin_update_service_request(uuid,text,numeric,text,timestamptz)') is null
     or to_regprocedure('public.admin_update_service_request(uuid,text,numeric,text)') is not null
     or to_regclass('public.service_request_deliveries') is null
     or not exists(select 1 from information_schema.columns where table_schema='public'
       and table_name='service_requests' and column_name='quote_expires_at')
     or not exists(select 1 from information_schema.columns where table_schema='public'
       and table_name='service_request_admin_events' and column_name='old_quote_expires_at')
     or not exists(select 1 from information_schema.columns where table_schema='public'
       and table_name='service_request_admin_events' and column_name='new_quote_expires_at')
     or not exists(select 1 from pg_indexes where schemaname='public'
       and indexname='service_request_deliveries_completed_at_idx')
     or not exists(select 1 from pg_indexes where schemaname='public'
       and indexname='service_requests_expiring_quotes_idx') then
    raise exception 'B8_T05_POSTFLIGHT: lifecycle RPCs, columns, table or indexes are incomplete';
  end if;

  if not has_function_privilege('authenticated','public.respond_to_service_request(uuid,text)','EXECUTE')
     or has_function_privilege('anon','public.respond_to_service_request(uuid,text)','EXECUTE')
     or not has_function_privilege('authenticated','public.admin_complete_service_request(uuid,text,text)','EXECUTE')
     or has_function_privilege('anon','public.admin_complete_service_request(uuid,text,text)','EXECUTE')
     or not has_function_privilege('authenticated','public.admin_update_service_request(uuid,text,numeric,text,timestamptz)','EXECUTE')
     or has_function_privilege('anon','public.admin_update_service_request(uuid,text,numeric,text,timestamptz)','EXECUTE') then
    raise exception 'B8_T05_POSTFLIGHT: lifecycle RPC grants are incorrect';
  end if;

  if not exists(select 1 from pg_class c where c.oid='public.service_request_deliveries'::regclass
      and c.relrowsecurity)
     or not exists(select 1 from pg_policies where schemaname='public'
      and tablename='service_request_deliveries'
      and policyname='service request participants read delivery'
      and cmd='SELECT' and qual ilike '%requester_user_id%'
      and qual ilike '%business_members%' and qual ilike '%super_admin%')
     or not has_table_privilege('authenticated','public.service_request_deliveries','SELECT')
     or has_table_privilege('authenticated','public.service_request_deliveries','INSERT')
     or has_table_privilege('authenticated','public.service_request_deliveries','UPDATE')
     or has_table_privilege('authenticated','public.service_request_deliveries','DELETE')
     or has_table_privilege('anon','public.service_request_deliveries','SELECT') then
    raise exception 'B8_T05_POSTFLIGHT: delivery RLS, participant policy or table grants are incorrect';
  end if;

  if not exists(select 1 from pg_trigger where not tgisinternal
      and tgname='trg_capture_service_request_status_event_f372'
      and tgrelid='public.service_requests'::regclass) then
    raise exception 'B8_T05_POSTFLIGHT: service request status history trigger is missing';
  end if;
  select pg_get_functiondef('public.capture_service_request_status_event_f372()'::regprocedure)
    into v_trigger_def;
  if position('tg_op = ''INSERT''' in v_trigger_def)=0
     or position('service_request_status_events' in v_trigger_def)=0
     or position('record_notification_delivery_failure' in v_trigger_def)=0 then
    raise exception 'B8_T05_POSTFLIGHT: initial history or non-blocking notification failure handling is missing';
  end if;

  raise notice 'B8_T05_POSTFLIGHT_OK: migration sequence, requester/assignee RPCs, delivery isolation and history trigger verified';
end;
$b8_t05_postflight$;

select e.version, m.name, m.version is not null as recorded_remotely
from (values
 ('20261219100204'),('20261219110000'),('20261219120000'),
 ('20261219130000'),('20261219140000'),('20261219150000')
) as e(version)
left join supabase_migrations.schema_migrations m on m.version=e.version
order by e.version;

rollback;
