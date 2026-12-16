do $verify$
declare
 v_id uuid;
 v_definition text;
 v_status text;
begin
 insert into public.ad_products values
 ('a2000000-0000-4000-8000-000000000001','HOME','HERO',true,'PAID');

 -- F4.06: payment by credits does not activate a future-start campaign.
 v_id:=public.purchase_promotion_with_credits(
   'a3000000-0000-4000-8000-000000000001',
   'a2000000-0000-4000-8000-000000000001',null,'Future campaign',
   now()+interval '2 days',array[]::text[],array[]::text[]);
 select status into v_status from public.business_promotions where id=v_id;
 if v_status<>'PENDING' then raise exception 'F406 activated a future campaign'; end if;
 select pg_get_functiondef('public.purchase_promotion_with_credits(uuid,uuid,uuid,text,timestamptz,text[],text[])'::regprocedure) into v_definition;
 if position('case when p_starts_at<=now() then ''ACTIVE'' else ''PENDING'' end' in v_definition)=0 then
   raise exception 'F406 activation window rewrite missing';
 end if;

 -- F4.07: a campaign cannot be manually activated before its start.
 begin
   perform public.admin_update_advertising_status('BUSINESS_PROMOTION',v_id,'ACTIVE','test reason',null,null,null);
   raise exception 'F407 accepted early campaign activation';
 exception when check_violation then
   if sqlerrm not like '%CAMPAIGN_START_DATE_NOT_REACHED%' then raise; end if;
 end;

 -- F4.09: payment issuance and campaign activation both enforce valid inventory.
 insert into public.partner_ad_products values
 ('a4000000-0000-4000-8000-000000000001','BAD','EXCLUSIVE',true);
 begin
   perform public.admin_issue_partner_ad_payment('a4000000-0000-4000-8000-000000000001','MPESA',null);
   raise exception 'F409 issued payment for invalid partner inventory';
 exception when raise_exception then
   if sqlerrm not like '%AD_PRODUCT_NOT_DELIVERABLE%' then raise; end if;
 end;

 insert into public.partner_ad_campaigns values
 ('a5000000-0000-4000-8000-000000000001','DIRECTORY','EXCLUSIVE','APPROVED');
 begin
   perform public.admin_transition_partner_ad_campaign('a5000000-0000-4000-8000-000000000001','ACTIVE');
   raise exception 'F409 activated invalid partner inventory';
 exception when raise_exception then
   if sqlerrm not like '%AD_PRODUCT_NOT_DELIVERABLE%' then raise; end if;
 end;

 insert into public.business_promotions(placement,slot,status,starts_at,ends_at)
 values('DIRECTORY','EXCLUSIVE','PENDING',now()-interval '1 hour',now()+interval '1 day')
 returning id into v_id;
 begin
   perform public.admin_update_advertising_status('BUSINESS_PROMOTION',v_id,'ACTIVE','test reason',null,null,null);
   raise exception 'F409 activated invalid business inventory';
 exception when raise_exception then
   if sqlerrm not like '%AD_PRODUCT_NOT_DELIVERABLE%' then raise; end if;
 end;

 select pg_get_functiondef('public.admin_issue_partner_ad_payment(uuid,text,numeric)'::regprocedure) into v_definition;
 if position('AD_PRODUCT_NOT_DELIVERABLE' in v_definition)=0 then raise exception 'F409 payment issuance guard missing'; end if;
 select pg_get_functiondef('public.admin_transition_partner_ad_campaign(uuid,text)'::regprocedure) into v_definition;
 if position('AD_PRODUCT_NOT_DELIVERABLE' in v_definition)=0 then raise exception 'F409 partner activation guard missing'; end if;
 select pg_get_functiondef('public.admin_update_advertising_status(text,uuid,text,text,text,text,numeric)'::regprocedure) into v_definition;
 if position('AD_PRODUCT_NOT_DELIVERABLE' in v_definition)=0 then raise exception 'F409 business activation guard missing'; end if;
end
$verify$;
