do $verify$
declare v_count integer; v_status text;
begin
 insert into public.businesses values('91000000-0000-4000-8000-000000000001','92000000-0000-4000-8000-000000000001');
 insert into public.business_members values('91000000-0000-4000-8000-000000000001','92000000-0000-4000-8000-000000000002','admin');
 insert into public.business_promotions values('93000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000001','Campaign','PENDING');
 update public.business_promotions set status='ACTIVE' where id='93000000-0000-4000-8000-000000000001';
 select count(*) into v_count from public.notifications where resource_id='93000000-0000-4000-8000-000000000001';
 if v_count<>2 then raise exception 'F414 expected owner and admin notifications, got %',v_count; end if;
 perform set_config('test.fail_notification','on',true);
 update public.business_promotions set status='PAUSED' where id='93000000-0000-4000-8000-000000000001';
 select status into v_status from public.business_promotions where id='93000000-0000-4000-8000-000000000001';
 if v_status<>'PAUSED' then raise exception 'Notification failure rolled back business campaign status'; end if;
 select count(*) into v_count from public.notification_delivery_failures where resource_id='93000000-0000-4000-8000-000000000001';
 if v_count<>1 then raise exception 'F414 did not record notification delivery failure'; end if;
 select count(*) into v_count from pg_trigger where tgname='business_promotion_status_notification_f414' and not tgisinternal;
 if v_count<>1 then raise exception 'F414 trigger missing or duplicated'; end if;
 select count(*) into v_count from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.proname='admin_confirm_business_promotion_mpesa_payment'
 and position('record_notification_delivery_failure' in pg_get_functiondef(p.oid))>0;
 if v_count<>1 then raise exception 'F413 idempotent nonblocking confirmation guard failed'; end if;
end
$verify$;
