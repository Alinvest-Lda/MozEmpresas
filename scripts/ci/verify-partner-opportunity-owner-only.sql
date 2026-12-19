insert into public.opportunities(id,partner_account_id,status)
values ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','DRAFT');
insert into public.opportunity_applications(id,opportunity_id,status)
values ('30000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','SUBMITTED');
set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000001',false);
select set_config('app.partner_account_id','20000000-0000-0000-0000-000000000001',false);
select set_config('app.partner_role','owner',false);
do $owner$ begin
 perform public.partner_change_opportunity_status_f372('10000000-0000-0000-0000-000000000001','PUBLISHED');
 perform public.partner_change_application_status_f372('30000000-0000-0000-0000-000000000001','UNDER_REVIEW');
end; $owner$;
select set_config('app.partner_role','manager',false);
do $legacy_manager$ begin
 begin
  perform public.partner_change_opportunity_status_f372('10000000-0000-0000-0000-000000000001','CLOSED');
  raise exception 'legacy manager unexpectedly changed opportunity status';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.partner_change_application_status_f372('30000000-0000-0000-0000-000000000001','SHORTLISTED');
  raise exception 'legacy manager unexpectedly changed application status';
 exception when insufficient_privilege then null;
 end;
end; $legacy_manager$;
reset role;
do $assert$ begin
 if (select status::text from public.opportunities where id='10000000-0000-0000-0000-000000000001') <> 'PUBLISHED' then
  raise exception 'owner opportunity transition did not persist or manager bypassed it';
 end if;
 if (select status from public.opportunity_applications where id='30000000-0000-0000-0000-000000000001') <> 'UNDER_REVIEW' then
  raise exception 'owner application transition did not persist or manager bypassed it';
 end if;
 if has_function_privilege('anon','public.partner_change_opportunity_status_f372(uuid,text)','EXECUTE')
 or has_function_privilege('anon','public.partner_change_application_status_f372(uuid,text)','EXECUTE') then
  raise exception 'anonymous execution remains enabled';
 end if;
end; $assert$;
