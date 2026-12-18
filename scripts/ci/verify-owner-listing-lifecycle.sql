set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
select public.owner_change_listing_status_f375(
 '10000000-0000-4000-8000-000000000001','PAUSED'
);
do $verify$
declare v_blocked boolean := false;
begin
  perform public.owner_change_listing_status_f375(
    '10000000-0000-4000-8000-000000000001','ARCHIVED'
  );

  v_blocked := false;
  begin
    perform public.owner_change_listing_status_f375(
      '10000000-0000-4000-8000-000000000001','PUBLISHED'
    );
  exception when others then
    v_blocked := sqlerrm like '%INVALID_LISTING_STATUS_TRANSITION%';
  end;
  if not v_blocked then raise exception 'archived listing was allowed to reopen'; end if;

  perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000004',false);
  v_blocked := false;
  begin
    perform public.owner_change_listing_status_f375(
      '10000000-0000-4000-8000-000000000002','PAUSED'
    );
  exception when others then
    v_blocked := sqlerrm like '%LISTING_FORBIDDEN%';
  end;
  if not v_blocked then raise exception 'unrelated user changed a listing'; end if;

  perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',false);
  perform public.owner_change_listing_status_f375(
    '10000000-0000-4000-8000-000000000002','PAUSED'
  );

  perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
  v_blocked := false;
  begin
    perform public.owner_change_listing_status_f375(
      '10000000-0000-4000-8000-000000000003','PAUSED'
    );
  exception when others then
    v_blocked := sqlerrm like '%LISTING_FORBIDDEN%';
  end;
  if not v_blocked then raise exception 'archived business listing was mutable'; end if;

  perform public.owner_change_listing_status_f375(
    '10000000-0000-4000-8000-000000000004','ARCHIVED'
  );

  if has_function_privilege('anon',
    'public.owner_change_listing_status_f375(uuid,public.listing_status)','EXECUTE') then
    raise exception 'anon can execute listing lifecycle RPC';
  end if;
  if has_function_privilege('service_role',
    'public.owner_change_listing_status_f375(uuid,public.listing_status)','EXECUTE') then
    raise exception 'service_role can execute listing lifecycle RPC';
  end if;
end
$verify$;
reset role;
