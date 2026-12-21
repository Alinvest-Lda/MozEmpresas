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

  -- A business manager may edit its listing even when another user created it.
  perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',false);
  update public.listings set title='Actualizada pelo gestor'
  where id='10000000-0000-4000-8000-000000000002';
  if not found then raise exception 'active business manager could not edit its listing'; end if;

  -- The recorded listing creator cannot bypass current business membership.
  perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);
  update public.listings set title='Tentativa do antigo proprietário'
  where id='10000000-0000-4000-8000-000000000002';
  if found then raise exception 'former listing creator edited a business listing without membership'; end if;

  -- Even a business owner cannot directly edit a listing after the business is archived.
  perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
  update public.listings set title='Tentativa em empresa arquivada'
  where id='10000000-0000-4000-8000-000000000003';
  if found then raise exception 'archived business listing accepted direct content update'; end if;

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

  -- Direct profile edits retain content fields, but status and ownership are RPC-only.
  perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
  update public.listings set title='Oferta editada pelo proprietário'
  where id='10000000-0000-4000-8000-000000000004';
  if (select title from public.listings where id='10000000-0000-4000-8000-000000000004')
     <> 'Oferta editada pelo proprietário' then
    raise exception 'owner could not update permitted listing content';
  end if;

  v_blocked := false;
  begin
    update public.listings set status='PUBLISHED'
    where id='10000000-0000-4000-8000-000000000004';
  exception when insufficient_privilege then
    v_blocked := true;
  end;
  if not v_blocked then raise exception 'direct listing status update bypassed lifecycle RPC'; end if;

  v_blocked := false;
  begin
    update public.listings set owner_id='20000000-0000-4000-8000-000000000004'
    where id='10000000-0000-4000-8000-000000000004';
  exception when insufficient_privilege then
    v_blocked := true;
  end;
  if not v_blocked then raise exception 'direct listing ownership update was accepted'; end if;

  if has_column_privilege('authenticated','public.listings','status','UPDATE')
     or has_column_privilege('authenticated','public.listings','owner_id','UPDATE')
     or not has_column_privilege('authenticated','public.listings','title','UPDATE') then
    raise exception 'listing column-level UPDATE grants are incorrect';
  end if;
  if not (select prosecdef from pg_proc where oid='public.owner_change_listing_status_f375(uuid,public.listing_status)'::regprocedure) then
    raise exception 'listing lifecycle RPC is not SECURITY DEFINER';
  end if;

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
