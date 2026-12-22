do $verify$
declare
 v_count integer;
 v_body text;
begin
 -- A user reply notifies only the active assignee, never every staff member.
 insert into public.support_messages(ticket_id,sender_user_id,sender_role,body)
 values('b1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000001','USER','PRIVATE_SUPPORT_MESSAGE_01');
 select count(*) into v_count from public.notifications
 where resource_id='b1000000-0000-4000-8000-000000000001';
 if v_count<>1 or not exists(select 1 from public.notifications where resource_id='b1000000-0000-4000-8000-000000000001' and user_id='a1000000-0000-4000-8000-000000000002') then
  raise exception 'Support user reply did not notify only the assigned staff member';
 end if;
 if exists(select 1 from public.notifications where body like '%PRIVATE_SUPPORT_MESSAGE_01%') then
  raise exception 'Support message content leaked into notification body';
 end if;

 -- A staff reply notifies the ticket owner, with no message text in notification.
 insert into public.support_messages(ticket_id,sender_user_id,sender_role,body)
 values('b1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000002','BACKOFFICE','PRIVATE_SUPPORT_MESSAGE_02');
 if not exists(select 1 from public.notifications where resource_id='b1000000-0000-4000-8000-000000000001' and user_id='a1000000-0000-4000-8000-000000000001') then
  raise exception 'Support staff reply did not notify ticket owner';
 end if;
 if exists(select 1 from public.notifications where body like '%PRIVATE_SUPPORT_MESSAGE_02%') then
  raise exception 'Staff message content leaked into notification body';
 end if;

 -- An unassigned ticket notifies all active Super Admins, excluding the requester.
 insert into public.support_messages(ticket_id,sender_user_id,sender_role,body)
 values('b1000000-0000-4000-8000-000000000002','a1000000-0000-4000-8000-000000000001','USER','PRIVATE_SUPPORT_MESSAGE_03');
 select count(*) into v_count from public.notifications
 where resource_id='b1000000-0000-4000-8000-000000000002';
 if v_count<>2 or exists(select 1 from public.notifications where resource_id='b1000000-0000-4000-8000-000000000002' and user_id='a1000000-0000-4000-8000-000000000001') then
  raise exception 'Unassigned support ticket did not notify active staff with requester exclusion';
 end if;
 if exists(select 1 from public.notifications where body like '%PRIVATE_SUPPORT_MESSAGE_03%') then
  raise exception 'Unassigned support message content leaked into notification body';
 end if;

 -- Notification failure is recorded without aborting the support message.
 perform set_config('test.fail_support_notification','on',true);
 insert into public.support_messages(ticket_id,sender_user_id,sender_role,body)
 values('b1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000002','BACKOFFICE','PRIVATE_SUPPORT_MESSAGE_04');
 select count(*) into v_count from public.support_messages where body='PRIVATE_SUPPORT_MESSAGE_04';
 if v_count<>1 then raise exception 'Notification failure rolled back support message'; end if;
 select count(*) into v_count from public.notification_delivery_failures
 where resource_id='b1000000-0000-4000-8000-000000000001' and source='support';
 if v_count<>1 then raise exception 'Support notification delivery failure was not recorded'; end if;
end;
$verify$;
