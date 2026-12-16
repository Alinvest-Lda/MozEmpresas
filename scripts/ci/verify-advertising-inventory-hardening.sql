do $verify$
declare v_definition text;v_count integer;
begin
 select pg_get_functiondef('public.purchase_promotion_with_credits(uuid,uuid,uuid,text,timestamptz)'::regprocedure) into v_definition;
 if position('PRODUCT_NOT_DELIVERABLE' in v_definition)=0 then raise exception 'F408 legacy credit checkout guard missing'; end if;
 select pg_get_functiondef('public.purchase_promotion_with_credits(uuid,uuid,uuid,text,timestamptz,text[],text[])'::regprocedure) into v_definition;
 if position('PRODUCT_NOT_DELIVERABLE' in v_definition)=0 then raise exception 'F408 current credit checkout guard missing'; end if;
 select pg_get_functiondef('public.request_promotion_with_mpesa(uuid,uuid,uuid,text,timestamptz,text[],text[])'::regprocedure) into v_definition;
 if position('PRODUCT_NOT_DELIVERABLE' in v_definition)=0 then raise exception 'F408 M-Pesa checkout guard missing'; end if;
 select pg_get_functiondef('public.partner_ad_request(uuid,text,text,timestamptz,timestamptz,jsonb)'::regprocedure) into v_definition;
 if position('AD_PRODUCT_NOT_DELIVERABLE' in v_definition)=0 then raise exception 'F408 legacy partner request guard missing'; end if;
 select pg_get_functiondef('public.partner_ad_request(uuid,text,text,timestamptz,timestamptz,jsonb,text)'::regprocedure) into v_definition;
 if position('AD_PRODUCT_NOT_DELIVERABLE' in v_definition)=0 then raise exception 'F408 partner request guard missing'; end if;
 select pg_get_functiondef('public.partner_ad_products_list()'::regprocedure) into v_definition;
 if position('p.surface=''DIRECTORY'' and p.slot in' in v_definition)=0 then raise exception 'F408 partner catalogue filter missing'; end if;

 insert into public.ad_products values
 ('a1000000-0000-4000-8000-000000000001','HOME','HERO',true,'PAID');
 begin
  insert into public.ad_products values
  ('a1000000-0000-4000-8000-000000000002','DIRECTORY','EXCLUSIVE',true,'PAID');
  raise exception 'F408 accepted invalid business inventory pair';
 exception when check_violation then null;
 end;
 insert into public.partner_ad_products(id,code,name,placement,surface,slot,duration_days,price_mzn,capacity,active)
 values
 ('b1000000-0000-4000-8000-000000000001','VALID','Valid','MARKETPLACE','MARKETPLACE','EXCLUSIVE',7,500,2,true);
 begin
  insert into public.partner_ad_products(id,code,name,placement,surface,slot,duration_days,price_mzn,capacity,active)
  values('b1000000-0000-4000-8000-000000000002','INVALID','Invalid','DIRECTORY','DIRECTORY','EXCLUSIVE',7,500,2,true);
  raise exception 'F408 accepted invalid partner inventory pair';
 exception when check_violation then null;
 end;
 select count(*) into v_count from public.partner_ad_products_list();
 if v_count<>1 then raise exception 'F408 catalogue exposed invalid or inactive product rows: %',v_count; end if;
end
$verify$;
