-- End-to-end tenant-isolation assertions for all six partner read RPCs.
begin;
set local role authenticated;

do $tenant_a$
declare
 v_id uuid; v_count integer; v_impressions bigint; v_clicks bigint; v_credit boolean;
begin
 perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
 if public.current_partner_account_id() is distinct from '10000000-0000-4000-8000-000000000001'::uuid then
  raise exception 'A: partner context did not resolve to Partner A';
 end if;
 select count(*),(array_agg(member_id))[1] into v_count,v_id from public.partner_account_members_list();
 if v_count<>1 or v_id is distinct from '40000000-0000-4000-8000-000000000001'::uuid then
  raise exception 'A: members RPC leaked or omitted members';
 end if;
 select account_id into v_id from public.partner_account_profile();
 if v_id is distinct from '10000000-0000-4000-8000-000000000001'::uuid then raise exception 'A: profile RPC crossed tenant boundary'; end if;
 select count(*),(array_agg(campaign_id))[1],min(impressions),min(clicks)
 into v_count,v_id,v_impressions,v_clicks from public.partner_ad_campaign_metrics();
 if v_count<>1 or v_id is distinct from '60000000-0000-4000-8000-000000000001'::uuid or v_impressions<>2 or v_clicks<>1 then
  raise exception 'A: campaign metrics RPC leaked or returned wrong aggregates';
 end if;
 select count(*),(array_agg(id))[1] into v_count,v_id from public.partner_ad_campaigns_list();
 if v_count<>1 or v_id is distinct from '60000000-0000-4000-8000-000000000001'::uuid then raise exception 'A: campaign list crossed tenant boundary'; end if;
 select count(*),bool_and(credit_payment_available) into v_count,v_credit from public.partner_ad_products_list();
 if v_count<>1 or v_credit is distinct from true then raise exception 'A: shared product catalogue or account credit eligibility is wrong'; end if;
 select count(*),(array_agg(id))[1] into v_count,v_id from public.partner_entitlements_list();
 if v_count<>1 or v_id is distinct from '80000000-0000-4000-8000-000000000001'::uuid then raise exception 'A: entitlement list crossed tenant boundary'; end if;
end
$tenant_a$;

do $tenant_b$
declare
 v_id uuid; v_count integer; v_impressions bigint; v_clicks bigint; v_credit boolean;
begin
 perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
 if public.current_partner_account_id() is distinct from '10000000-0000-4000-8000-000000000002'::uuid then
  raise exception 'B: partner context did not resolve to Partner B';
 end if;
 select count(*),(array_agg(member_id))[1] into v_count,v_id from public.partner_account_members_list();
 if v_count<>1 or v_id is distinct from '40000000-0000-4000-8000-000000000002'::uuid then raise exception 'B: members RPC leaked or omitted members'; end if;
 select account_id into v_id from public.partner_account_profile();
 if v_id is distinct from '10000000-0000-4000-8000-000000000002'::uuid then raise exception 'B: profile RPC crossed tenant boundary'; end if;
 select count(*),(array_agg(campaign_id))[1],min(impressions),min(clicks)
 into v_count,v_id,v_impressions,v_clicks from public.partner_ad_campaign_metrics();
 if v_count<>1 or v_id is distinct from '60000000-0000-4000-8000-000000000002'::uuid or v_impressions<>1 or v_clicks<>1 then
  raise exception 'B: campaign metrics RPC leaked or returned wrong aggregates';
 end if;
 select count(*),(array_agg(id))[1] into v_count,v_id from public.partner_ad_campaigns_list();
 if v_count<>1 or v_id is distinct from '60000000-0000-4000-8000-000000000002'::uuid then raise exception 'B: campaign list crossed tenant boundary'; end if;
 select count(*),bool_and(credit_payment_available) into v_count,v_credit from public.partner_ad_products_list();
 if v_count<>1 or v_credit is distinct from false then raise exception 'B: product credit eligibility leaked from Partner A'; end if;
 select count(*),(array_agg(id))[1] into v_count,v_id from public.partner_entitlements_list();
 if v_count<>1 or v_id is distinct from '80000000-0000-4000-8000-000000000002'::uuid then raise exception 'B: entitlement list crossed tenant boundary'; end if;
end
$tenant_b$;

-- Financial records and payment adjustments are scoped by the active partner account.
do $financial_tenant_isolation$
declare v_count integer;
begin
 perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
 select count(*) into v_count from public.financial_documents;
 if v_count<>1 or not exists(select 1 from public.financial_documents where id='90000000-0000-4000-8000-000000000001') then
  raise exception 'A: financial documents crossed partner-account boundary';
 end if;
 select count(*) into v_count from public.financial_payments;
 if v_count<>1 or not exists(select 1 from public.financial_payments where id='91000000-0000-4000-8000-000000000001') then
  raise exception 'A: financial payments crossed partner-account boundary';
 end if;
 select count(*) into v_count from public.partner_ad_payment_orders;
 if v_count<>1 or not exists(select 1 from public.partner_ad_payment_orders where id='92000000-0000-4000-8000-000000000001') then
  raise exception 'A: partner payment orders crossed tenant boundary';
 end if;
 select count(*) into v_count from public.partner_ad_payment_adjustments;
 if v_count<>1 or not exists(select 1 from public.partner_ad_payment_adjustments where id='93000000-0000-4000-8000-000000000001') then
  raise exception 'A: partner payment adjustments crossed tenant boundary';
 end if;

 perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
 select count(*) into v_count from public.financial_documents;
 if v_count<>1 or not exists(select 1 from public.financial_documents where id='90000000-0000-4000-8000-000000000002') then
  raise exception 'B: financial documents crossed partner-account boundary';
 end if;
 select count(*) into v_count from public.financial_payments;
 if v_count<>1 or not exists(select 1 from public.financial_payments where id='91000000-0000-4000-8000-000000000002') then
  raise exception 'B: financial payments crossed partner-account boundary';
 end if;
 select count(*) into v_count from public.partner_ad_payment_orders;
 if v_count<>1 or not exists(select 1 from public.partner_ad_payment_orders where id='92000000-0000-4000-8000-000000000002') then
  raise exception 'B: partner payment orders crossed tenant boundary';
 end if;
 select count(*) into v_count from public.partner_ad_payment_adjustments;
 if v_count<>1 or not exists(select 1 from public.partner_ad_payment_adjustments where id='93000000-0000-4000-8000-000000000002') then
  raise exception 'B: partner payment adjustments crossed tenant boundary';
 end if;

 perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',true);
 if exists(select 1 from public.financial_documents)
 or exists(select 1 from public.financial_payments)
 or exists(select 1 from public.partner_ad_payment_orders)
 or exists(select 1 from public.partner_ad_payment_adjustments) then
  raise exception 'Unaffiliated user can read partner financial records';
 end if;
end
$financial_tenant_isolation$;

do $grant_check$
begin
 if has_function_privilege('anon','public.partner_account_members_list()','EXECUTE')
 or has_function_privilege('anon','public.partner_account_profile()','EXECUTE')
 or has_function_privilege('anon','public.partner_ad_campaign_metrics()','EXECUTE')
 or has_function_privilege('anon','public.partner_ad_campaigns_list()','EXECUTE')
 or has_function_privilege('anon','public.partner_ad_products_list()','EXECUTE')
 or has_function_privilege('anon','public.partner_entitlements_list()','EXECUTE') then
  raise exception 'Anonymous role unexpectedly has access to a partner read RPC';
 end if;
end
$grant_check$;

rollback;
