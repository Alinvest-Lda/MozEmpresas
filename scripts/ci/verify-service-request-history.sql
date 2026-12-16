-- Verify initial event, status transition and notification behavior.
do $verify_service_request_history$
declare
  v_service uuid := gen_random_uuid();
  v_request uuid := gen_random_uuid();
  v_user uuid := gen_random_uuid();
  v_count integer;
begin
  insert into public.platform_services(id,name) values(v_service,'E2E service');
  insert into public.service_requests(id,service_id,requester_user_id,status)
  values(v_request,v_service,v_user,'REQUESTED');

  select count(*) into v_count
  from public.service_request_status_events
  where service_request_id=v_request and from_status is null and to_status='REQUESTED';
  if v_count <> 1 then raise exception 'Initial REQUESTED history event missing or duplicated'; end if;

  update public.service_requests set status='IN_REVIEW' where id=v_request;
  select count(*) into v_count
  from public.service_request_status_events
  where service_request_id=v_request and from_status='REQUESTED' and to_status='IN_REVIEW';
  if v_count <> 1 then raise exception 'Status transition history event missing or duplicated'; end if;

  select count(*) into v_count
  from public.notifications
  where user_id=v_user and resource_type='SERVICE_REQUEST' and resource_id=v_request
    and type='SERVICE_REQUEST_UPDATED';
  if v_count <> 1 then raise exception 'Requester status notification missing or duplicated'; end if;

  update public.service_requests set status='IN_REVIEW' where id=v_request;
  select count(*) into v_count from public.service_request_status_events where service_request_id=v_request;
  if v_count <> 2 then raise exception 'No-op status update generated an unexpected history event'; end if;

  create trigger trg_fail_service_notification_insert
    before insert on public.notifications
    for each row execute function public.fail_service_notification_insert();

  update public.service_requests set status='APPROVED' where id=v_request;
  select count(*) into v_count from public.service_requests where id=v_request and status='APPROVED';
  if v_count <> 1 then raise exception 'Notification failure incorrectly blocked service status transition'; end if;

  select count(*) into v_count from public.notification_delivery_failures
  where domain='services' and source='capture_service_request_status_event_f372'
    and resource_type='SERVICE_REQUEST' and resource_id=v_request;
  if v_count <> 1 then raise exception 'Notification delivery failure was not recorded'; end if;
end;
$verify_service_request_history$;
