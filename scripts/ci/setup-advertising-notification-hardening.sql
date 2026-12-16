create role anon;
create role authenticated;
create role service_role;
create table public.businesses(id uuid primary key,owner_id uuid);
create table public.business_members(business_id uuid,user_id uuid,role text);
create table public.business_promotions(id uuid primary key,business_id uuid,title text,status text);
create table public.notifications(id bigint generated always as identity primary key,user_id uuid,type text,title text,body text,resource_type text,resource_id uuid);
create table public.notification_delivery_failures(id bigint generated always as identity primary key,source text,routine text,resource_type text,resource_id uuid,sqlstate text,created_at timestamptz default now());
create or replace function public.record_notification_delivery_failure(p_source text,p_routine text,p_resource_type text,p_resource_id uuid,p_sqlstate text)
returns void language sql security definer set search_path=pg_catalog,public,pg_temp
as $$ insert into public.notification_delivery_failures(source,routine,resource_type,resource_id,sqlstate) values(p_source,p_routine,p_resource_type,p_resource_id,p_sqlstate) $$;
create or replace function public.admin_confirm_business_promotion_mpesa_payment(p_promotion_id uuid,p_payment_reference text,p_amount_mzn numeric,p_notes text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,pg_temp
as $function$
begin
 begin
  insert into public.notifications(user_id,type,title,body,resource_type,resource_id) values(null,'ADVERTISING','Paid','Paid','BUSINESS_PROMOTION',p_promotion_id);
 exception when others then
  perform public.record_notification_delivery_failure('payments','admin_confirm_business_promotion_mpesa_payment','BUSINESS_PROMOTION',p_promotion_id,SQLSTATE);
 end;
 return jsonb_build_object('promotion_id',p_promotion_id);
end;
$function$;
create or replace function public.fail_test_notification_insert() returns trigger language plpgsql set search_path=pg_catalog,public,pg_temp
as $function$ begin if current_setting('test.fail_notification',true)='on' then raise exception 'TEST_NOTIFICATION_DELIVERY_FAILURE'; end if; return new; end $function$;
create trigger fail_test_notification_insert before insert on public.notifications for each row execute function public.fail_test_notification_insert();
