-- Negative and positive tenant-isolation assertions for partner campaign creation.
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
do $tenant_a$
declare v_campaign uuid;
begin
 v_campaign:=public.partner_ad_request(
  '50000000-0000-4000-8000-000000000001','Campanha A','Objectivo A',
  now()+interval '1 day',now()+interval '3 days',
  '[{"type":"CITY","value":"Maputo"}]'::jsonb,'MPESA');
 if not exists(select 1 from public.partner_ad_campaigns where id=v_campaign and account_id='10000000-0000-4000-8000-000000000001' and title='Campanha A') then
  raise exception 'Partner A campaign was not bound exclusively to account A';
 end if;
 if not exists(select 1 from public.partner_ad_targets where campaign_id=v_campaign and target_type='CITY' and target_value='Maputo') then
  raise exception 'Partner A target was not persisted';
 end if;
end
$tenant_a$;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
do $tenant_b$
declare v_campaign uuid;
begin
 v_campaign:=public.partner_ad_request(
  '50000000-0000-4000-8000-000000000001','Campanha B','Objectivo B',
  now()+interval '1 day',now()+interval '3 days',
  '[{"type":"PROVINCE","value":"Sofala"}]'::jsonb,'MPESA');
 if not exists(select 1 from public.partner_ad_campaigns where id=v_campaign and account_id='10000000-0000-4000-8000-000000000002' and title='Campanha B') then
  raise exception 'Partner B campaign was not bound exclusively to account B';
 end if;
 if exists(select 1 from public.partner_ad_campaigns where id=v_campaign and account_id='10000000-0000-4000-8000-000000000001') then
  raise exception 'Partner B campaign crossed into account A';
 end if;
end
$tenant_b$;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',true);
do $viewer_denied$
begin
 begin
  perform public.partner_ad_request(
   '50000000-0000-4000-8000-000000000001','Campanha C','Objectivo C',
   now()+interval '1 day',now()+interval '3 days','[]'::jsonb,'MPESA');
  raise exception 'Read-only partner role unexpectedly created a campaign';
 exception when raise_exception then
  if sqlerrm<>'FORBIDDEN' then raise; end if;
 end;
 if exists(select 1 from public.partner_ad_campaigns where title='Campanha C') then
  raise exception 'Denied viewer request left a campaign behind';
 end if;
end
$viewer_denied$;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000004',true);
do $no_partner_denied$
begin
 begin
  perform public.partner_ad_request(
   '50000000-0000-4000-8000-000000000001','Campanha sem conta','Objectivo',
   now()+interval '1 day',now()+interval '3 days','[]'::jsonb,'MPESA');
  raise exception 'User without partner membership unexpectedly created a campaign';
 exception when raise_exception then
  if sqlerrm<>'PARTNER_ACCOUNT_REQUIRED' then raise; end if;
 end;
 if exists(select 1 from public.partner_ad_campaigns where title='Campanha sem conta') then
  raise exception 'Unaffiliated request left a campaign behind';
 end if;
end
$no_partner_denied$;
reset role;
do $acl$
begin
 if has_function_privilege('anon','public.partner_ad_request(uuid,text,text,timestamptz,timestamptz,jsonb,text)','EXECUTE')
 or has_function_privilege('public','public.partner_ad_request(uuid,text,text,timestamptz,timestamptz,jsonb,text)','EXECUTE') then
  raise exception 'Partner ad request RPC is exposed to anon or PUBLIC';
 end if;
 if not has_function_privilege('authenticated','public.partner_ad_request(uuid,text,text,timestamptz,timestamptz,jsonb,text)','EXECUTE') then
  raise exception 'Authenticated role cannot call partner ad request RPC';
 end if;
end
$acl$;
rollback;
