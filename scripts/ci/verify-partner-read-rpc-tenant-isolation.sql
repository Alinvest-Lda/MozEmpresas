-- E2E isolation assertions for two distinct Partner organizations.
-- Execute as authenticated, changing only the JWT subject between tenant sessions.
set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
do $tenant_a$
declare n integer; v uuid; s text; credit boolean; v_impressions bigint; v_clicks bigint;
begin
 if public.current_partner_account_id() <> '10000000-0000-4000-8000-000000000001'::uuid then raise exception 'A context mismatch'; end if;
 select count(*) into n from public.partner_account_members_list();
 if n<>1 or exists(select 1 from public.partner_account_members_list() where email='b@example.test') then raise exception 'A members leakage'; end if;
 select account_id,account_name into v,s from public.partner_account_profile();
 if v<>'10000000-0000-4000-8000-000000000001'::uuid or s<>'Organização A' then raise exception 'A profile leakage'; end if;
 select count(*) into n from public.partner_ad_campaigns_list() where id='60000000-0000-4000-8000-000000000003';
 if n<>0 then raise exception 'A campaigns leakage'; end if;
 select count(*) into n from public.partner_ad_campaign_metrics() where campaign_id='60000000-0000-4000-8000-000000000003';
 if n<>0 then raise exception 'A metrics leakage'; end if;
 select m.impressions,m.clicks into v_impressions,v_clicks from public.partner_ad_campaign_metrics() m where campaign_id='60000000-0000-4000-8000-000000000001';
 if v_impressions<>1 or v_clicks<>1 then raise exception 'A metrics incorrect'; end if;
 select count(*) into n from public.partner_entitlements_list() where id='80000000-0000-4000-8000-000000000002';
 if n<>0 then raise exception 'A entitlements leakage'; end if;
 select credit_payment_available into credit from public.partner_ad_products_list() where id='50000000-0000-4000-8000-000000000001';
 if credit is distinct from true then raise exception 'A product credit eligibility incorrect'; end if;
end;
$tenant_a$;

select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',false);
do $tenant_b$
declare n integer; v uuid; s text; credit boolean; v_impressions bigint; v_clicks bigint;
begin
 if public.current_partner_account_id() <> '10000000-0000-4000-8000-000000000002'::uuid then raise exception 'B context mismatch'; end if;
 select count(*) into n from public.partner_account_members_list();
 if n<>1 or exists(select 1 from public.partner_account_members_list() where email='a@example.test') then raise exception 'B members leakage'; end if;
 select account_id,account_name into v,s from public.partner_account_profile();
 if v<>'10000000-0000-4000-8000-000000000002'::uuid or s<>'Organização B' then raise exception 'B profile leakage'; end if;
 select count(*) into n from public.partner_ad_campaigns_list() where id in
 ('60000000-0000-4000-8000-000000000001','60000000-0000-4000-8000-000000000002');
 if n<>0 then raise exception 'B campaigns leakage'; end if;
 select count(*) into n from public.partner_ad_campaign_metrics() where campaign_id<>'60000000-0000-4000-8000-000000000003';
 if n<>0 then raise exception 'B metrics leakage'; end if;
 select m.impressions,m.clicks into v_impressions,v_clicks from public.partner_ad_campaign_metrics() m where campaign_id='60000000-0000-4000-8000-000000000003';
 if v_impressions<>1 or v_clicks<>0 then raise exception 'B metrics incorrect'; end if;
 select count(*) into n from public.partner_entitlements_list() where id='80000000-0000-4000-8000-000000000001';
 if n<>0 then raise exception 'B entitlements leakage'; end if;
 select credit_payment_available into credit from public.partner_ad_products_list() where id='50000000-0000-4000-8000-000000000001';
 if credit is distinct from false then raise exception 'B product credit eligibility leaked from A wallet'; end if;
end;
$tenant_b$;

select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);
do $unassigned$
declare n integer; credit boolean;
begin
 if public.current_partner_account_id() is not null then raise exception 'Unassigned user resolved to tenant'; end if;
 if (select count(*) from public.partner_account_members_list())<>0 then raise exception 'Unassigned members should be empty'; end if;
 if (select count(*) from public.partner_account_profile())<>0 then raise exception 'Unassigned profile should be empty'; end if;
 if (select count(*) from public.partner_ad_campaigns_list())<>0 then raise exception 'Unassigned campaigns should be empty'; end if;
 if (select count(*) from public.partner_ad_campaign_metrics())<>0 then raise exception 'Unassigned metrics should be empty'; end if;
 if (select count(*) from public.partner_entitlements_list())<>0 then raise exception 'Unassigned entitlements should be empty'; end if;
 select credit_payment_available into credit from public.partner_ad_products_list() where id='50000000-0000-4000-8000-000000000001';
 if credit is distinct from false then raise exception 'Unassigned product credit eligibility must fail closed'; end if;
end;
$unassigned$;
reset role;
