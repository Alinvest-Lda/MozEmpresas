-- Run after the F3.73 migration.
set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
select public.owner_change_opportunity_status_f373(
 '10000000-0000-4000-8000-000000000001','PUBLISHED'
);
do $verify$
declare
  v_blocked boolean := false;
begin
  begin
    perform public.owner_change_opportunity_status_f373(
      '10000000-0000-4000-8000-000000000001','ARCHIVED'
    );
    -- PUBLISHED -> ARCHIVED is allowed; this call must succeed.
  exception when others then
    raise exception 'valid owner transition unexpectedly failed: %', sqlerrm;
  end;

  begin
    perform public.owner_change_opportunity_status_f373(
      '10000000-0000-4000-8000-000000000001','PUBLISHED'
    );
  exception when others then
    v_blocked := sqlerrm like '%INVALID_OPPORTUNITY_STATUS_TRANSITION%';
  end;
  if not v_blocked then raise exception 'invalid transition was not rejected'; end if;

  perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',false);
  v_blocked := false;
  begin
    perform public.owner_change_opportunity_status_f373(
      '10000000-0000-4000-8000-000000000001','DRAFT'
    );
  exception when others then
    v_blocked := sqlerrm like '%OPPORTUNITY_FORBIDDEN%';
  end;
  if not v_blocked then raise exception 'non-owner changed another owner opportunity'; end if;

  perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
  v_blocked := false;
  begin
    perform public.owner_change_opportunity_status_f373(
      '10000000-0000-4000-8000-000000000003','PUBLISHED'
    );
  exception when others then
    v_blocked := sqlerrm like '%OPPORTUNITY_FORBIDDEN%';
  end;
  if not v_blocked then raise exception 'personal owner changed partner opportunity'; end if;

  if has_function_privilege('anon',
    'public.owner_change_opportunity_status_f373(uuid,text)','EXECUTE') then
    raise exception 'anon can execute owner opportunity lifecycle RPC';
  end if;
  if has_function_privilege('service_role',
    'public.owner_change_opportunity_status_f373(uuid,text)','EXECUTE') then
    raise exception 'service_role can execute owner opportunity lifecycle RPC';
  end if;
end
$verify$;
reset role;
