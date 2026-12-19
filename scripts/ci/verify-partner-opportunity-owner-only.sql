insert into public.opportunities(id,partner_account_id,owner_id,status)
values ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','DRAFT');
insert into public.opportunity_applications(id,opportunity_id,applicant_user_id,status)
values ('30000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001','SUBMITTED');

set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000001',false);
select set_config('app.partner_account_id','20000000-0000-0000-0000-000000000001',false);
select set_config('app.partner_role','owner',false);
do $owner$ declare v_count integer; begin
 perform public.partner_change_opportunity_status_f372('10000000-0000-0000-0000-000000000001','PUBLISHED');
 perform public.partner_change_application_status_f372('30000000-0000-0000-0000-000000000001','UNDER_REVIEW');
 update public.opportunities set status='CLOSED' where id='10000000-0000-0000-0000-000000000001';
 get diagnostics v_count = row_count;
 if v_count<>0 then raise exception 'owner bypassed opportunity state machine through direct table UPDATE'; end if;
 update public.opportunity_applications set status='SHORTLISTED' where id='30000000-0000-0000-0000-000000000001';
 get diagnostics v_count = row_count;
 if v_count<>0 then raise exception 'owner bypassed application state machine through direct table UPDATE'; end if;
 insert into public.opportunities(id,partner_account_id,owner_id,status)
 values ('10000000-0000-0000-0000-000000000003','20000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','DRAFT');
end; $owner$;

select set_config('app.partner_role','manager',false);
do $legacy_manager$ declare v_count integer; begin
 select count(*) into v_count from public.opportunities where id='10000000-0000-0000-0000-000000000001';
 if v_count<>0 then raise exception 'legacy manager can read partner opportunity'; end if;
 select count(*) into v_count from public.opportunity_applications where id='30000000-0000-0000-0000-000000000001';
 if v_count<>0 then raise exception 'legacy manager can read partner application'; end if;
 update public.opportunities set status='CLOSED' where id='10000000-0000-0000-0000-000000000001';
 get diagnostics v_count = row_count;
 if v_count<>0 then raise exception 'legacy manager can update partner opportunity'; end if;
 begin
  insert into public.opportunities(id,partner_account_id,owner_id,status)
  values ('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','DRAFT');
  raise exception 'legacy manager unexpectedly inserted partner opportunity';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.partner_change_opportunity_status_f372('10000000-0000-0000-0000-000000000001','CLOSED');
  raise exception 'legacy manager unexpectedly changed opportunity through RPC';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.partner_change_application_status_f372('30000000-0000-0000-0000-000000000001','SHORTLISTED');
  raise exception 'legacy manager unexpectedly changed application through RPC';
 exception when insufficient_privilege then null;
 end;
end; $legacy_manager$;
reset role;

do $assert$ begin
 if (select status::text from public.opportunities where id='10000000-0000-0000-0000-000000000001') <> 'PUBLISHED' then
  raise exception 'owner opportunity transition did not persist or direct update bypassed it';
 end if;
 if (select status from public.opportunity_applications where id='30000000-0000-0000-0000-000000000001') <> 'UNDER_REVIEW' then
  raise exception 'owner application transition did not persist or direct update bypassed it';
 end if;
 if has_function_privilege('anon','public.partner_change_opportunity_status_f372(uuid,text)','EXECUTE')
 or has_function_privilege('anon','public.partner_change_application_status_f372(uuid,text)','EXECUTE') then
  raise exception 'anonymous execution remains enabled';
 end if;
end; $assert$;
