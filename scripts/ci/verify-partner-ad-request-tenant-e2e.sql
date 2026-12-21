-- Negative and positive tenant-isolation assertions for partner campaign creation.
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
do $tenant_a$
begin
 perform public.partner_ad_request(
  '50000000-0000-4000-8000-000000000001','Campanha A','Objectivo A',
  now()+interval '1 day',now()+interval '3 days',
  '[{"type":"CITY","value":"Maputo"}]'::jsonb,'MPESA');
end
$tenant_a$;
reset role;
do $assert_a$
begin
 if not exists(select 1 from public.partner_ad_campaigns
  where account_id='10000000-0000-4000-8000-000000000001' and title='Campanha A') then
  raise exception 'Partner A campaign was not bound exclusively to account A';
 end if;
 if not exists(select 1 from public.partner_ad_targets t join public.partner_ad_campaigns c on c.id=t.campaign_id
  where c.account_id='10000000-0000-4000-8000-000000000001' and c.title='Campanha A'
   and t.target_type='CITY' and t.target_value='Maputo') then
  raise exception 'Partner A target was not persisted under account A campaign';
 end if;
end
$assert_a$;

set local role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
do $tenant_b$
begin
 perform public.partner_ad_request(
  '50000000-0000-4000-8000-000000000001','Campanha B','Objectivo B',
  now()+interval '1 day',now()+interval '3 days',
  '[{"type":"PROVINCE","value":"Sofala"}]'::jsonb,'MPESA');
end
$tenant_b$;
reset role;
do $assert_b$
begin
 if not exists(select 1 from public.partner_ad_campaigns
  where account_id='10000000-0000-4000-8000-000000000002' and title='Campanha B') then
  raise exception 'Partner B campaign was not bound exclusively to account B';
 end if;
 if exists(select 1 from public.partner_ad_campaigns
  where account_id='10000000-0000-4000-8000-000000000001' and title='Campanha B') then
  raise exception 'Partner B campaign crossed into account A';
 end if;
 if not exists(select 1 from public.partner_ad_targets t join public.partner_ad_campaigns c on c.id=t.campaign_id
  where c.account_id='10000000-0000-4000-8000-000000000002' and c.title='Campanha B'
   and t.target_type='PROVINCE' and t.target_value='Sofala') then
  raise exception 'Partner B target was not persisted under account B campaign';
 end if;
end
$assert_b$;

set local role authenticated;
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
end
$viewer_denied$;
reset role;
do $assert_viewer$
begin
 if exists(select 1 from public.partner_ad_campaigns where title='Campanha C') then
  raise exception 'Denied viewer request left a campaign behind';
 end if;
end
$assert_viewer$;

set local role authenticated;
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
end
$no_partner_denied$;
reset role;
do $assert_no_partner$
begin
 if exists(select 1 from public.partner_ad_campaigns where title='Campanha sem conta') then
  raise exception 'Unaffiliated request left a campaign behind';
 end if;
end
$assert_no_partner$;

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
