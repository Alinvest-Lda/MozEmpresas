select public.fail_mpesa_partner_ad_payment(null,null,0,null);
select public.admin_confirm_business_promotion_mpesa_payment(null,'',0,'');
insert into public.business_promotions(id) values ('00000000-0000-4000-8000-000000000103');
insert into public.partner_ad_campaigns(id) values ('00000000-0000-4000-8000-000000000104');

do $assert$
declare v_count integer;
begin
 select count(*) into v_count from public.notification_delivery_failures;
 if v_count <> 4 then raise exception 'Expected 4 durable notification failure rows, got %',v_count; end if;
 if exists(select 1 from public.notification_delivery_failures where sqlstate_code <> 'P0001') then
   raise exception 'Failure ledger did not retain SQLSTATE';
 end if;
 if exists(select 1 from public.notification_delivery_failures where source_function not in (
  'fail_mpesa_partner_ad_payment','admin_confirm_business_promotion_mpesa_payment',
  'capture_advertising_admin_status_event','record_partner_ad_campaign_status_event'
 )) then raise exception 'Unexpected source function in failure ledger'; end if;
end;$assert$;

select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',false);
set role authenticated;
do $admin$
declare v_id uuid; v_count integer;
begin
 select id into v_id from public.notification_delivery_failures order by occurred_at limit 1;
 perform public.admin_acknowledge_notification_delivery_failure(v_id,'Falha analisada e causa registada');
 select count(*) into v_count from public.notification_delivery_failures where acknowledged_at is not null;
 if v_count <> 1 then raise exception 'Super Admin acknowledgement did not persist'; end if;
end;$admin$;
reset role;

select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000002',false);
set role authenticated;
do $user$
declare v_count integer;
begin
 select count(*) into v_count from public.notification_delivery_failures;
 if v_count <> 0 then raise exception 'Non-admin can read notification failure ledger'; end if;
 begin
  perform public.admin_acknowledge_notification_delivery_failure(
   (select id from public.notification_delivery_failures limit 1),'Tentativa não autorizada'
  );
  raise exception 'Non-admin acknowledgement unexpectedly succeeded';
 exception when sqlstate '42501' then null;
 end;
end;$user$;
reset role;
