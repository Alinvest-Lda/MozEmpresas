-- End-to-end verification of the B8-T05 service-request lifecycle.
do $verify_service_request_t05$
declare
  v_service constant uuid := '30000000-0000-4000-8000-000000000001';
  v_request constant uuid := '40000000-0000-4000-8000-000000000001';
  v_expired_request constant uuid := '40000000-0000-4000-8000-000000000002';
  v_requester constant uuid := '10000000-0000-4000-8000-000000000001';
  v_admin constant uuid := '10000000-0000-4000-8000-000000000002';
  v_assignee constant uuid := '10000000-0000-4000-8000-000000000003';
  v_other_admin constant uuid := '10000000-0000-4000-8000-000000000004';
  v_result jsonb;
  v_count integer;
begin
  insert into auth.users(id) values(v_requester),(v_admin),(v_assignee),(v_other_admin);
  insert into public.platform_members(user_id,active,role)
  values(v_admin,true,'super_admin'),(v_assignee,true,'super_admin'),(v_other_admin,true,'super_admin');
  insert into public.platform_services(id,name) values(v_service,'Serviço E2E');

  -- Admin quotes the request and sets an explicit validity window.
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  insert into public.service_requests(id,service_id,requester_user_id,status)
  values(v_request,v_service,v_requester,'REQUESTED');
  -- The lifecycle requires the request to enter review before a quote is issued.
  perform public.admin_update_service_request(
    v_request,'UNDER_REVIEW',null,'Análise inicial do pedido'
  );
  perform public.admin_update_service_request(
    v_request,'QUOTED',1600,'Proposta comercial emitida',
    now()+interval '2 days'
  );
  select count(*) into v_count
  from public.service_request_admin_events
  where service_request_id=v_request
    and event_type='STATUS_CHANGED'
    and new_status='QUOTED'
    and new_quote_expires_at is not null;
  if v_count<>1 then raise exception 'TEST: quote issuance audit missing'; end if;

  -- A same-state quote revision updates the commercial audit and notifies the requester.
  perform public.admin_update_service_request(
    v_request,'QUOTED',1750,'Actualização da proposta',
    now()+interval '3 days'
  );
  select count(*) into v_count from public.notifications
  where user_id=v_requester and resource_id=v_request and type='SERVICE_REQUEST_UPDATED';
  if v_count<2 then raise exception 'TEST: quote notifications missing'; end if;

  -- A different user cannot accept the quote.
  perform set_config('request.jwt.claim.sub',v_other_admin::text,true);
  begin
    perform public.respond_to_service_request(v_request,'ACCEPT');
    raise exception 'TEST: non-requester accepted service quote';
  exception when insufficient_privilege then
    if sqlerrm<>'SERVICE_REQUEST_NOT_REQUESTER' then raise; end if;
  end;

  -- Requester acceptance is authoritative and retry-safe.
  perform set_config('request.jwt.claim.sub',v_requester::text,true);
  v_result:=public.respond_to_service_request(v_request,'ACCEPT');
  if v_result->>'status'<>'ACCEPTED' or coalesce((v_result->>'already_applied')::boolean,true) then
    raise exception 'TEST: requester quote acceptance failed';
  end if;
  v_result:=public.respond_to_service_request(v_request,'ACCEPT');
  if coalesce((v_result->>'already_applied')::boolean,false) is not true then
    raise exception 'TEST: requester acceptance retry was not idempotent';
  end if;

  -- Assignment is atomic and closes the requester/assignee notification loop.
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  perform public.admin_assign_service_request(v_request,v_assignee,'Atribuição operacional');
  select count(*) into v_count from public.notifications
  where resource_id=v_request and user_id in (v_requester,v_assignee)
    and type='SERVICE_REQUEST_UPDATED';
  if v_count<4 then raise exception 'TEST: assignment notifications missing'; end if;

  -- Only the assigned operator may start execution.
  perform set_config('request.jwt.claim.sub',v_other_admin::text,true);
  begin
    perform public.admin_update_service_request(
      v_request,'IN_PROGRESS',1750,'Início da execução'
    );
    raise exception 'TEST: non-assignee started service execution';
  exception when insufficient_privilege then
    if sqlerrm<>'SERVICE_REQUEST_NOT_ASSIGNEE' then raise; end if;
  end;

  perform set_config('request.jwt.claim.sub',v_assignee::text,true);
  perform public.admin_update_service_request(
    v_request,'IN_PROGRESS',1750,'Início da execução'
  );

  -- A generic status update cannot bypass the delivery record.
  begin
    perform public.admin_update_service_request(
      v_request,'COMPLETED',1750,'Conclusão indevida'
    );
    raise exception 'TEST: generic RPC completed service without delivery';
  exception when check_violation then
    if sqlerrm<>'SERVICE_REQUEST_COMPLETION_REQUIRES_DELIVERY' then raise; end if;
  end;

  -- Completion requires an accountable delivery and is safe to retry exactly once.
  v_result:=public.admin_complete_service_request(
    v_request,
    'Trabalho concluído, validado e entregue ao solicitante com todos os elementos acordados.',
    'Entrega validada com o solicitante'
  );
  if v_result->>'status'<>'COMPLETED' then raise exception 'TEST: service delivery completion failed'; end if;
  v_result:=public.admin_complete_service_request(
    v_request,
    'Trabalho concluído, validado e entregue ao solicitante com todos os elementos acordados.',
    'Entrega validada com o solicitante'
  );
  if coalesce((v_result->>'already_applied')::boolean,false) is not true then
    raise exception 'TEST: exact delivery retry was not idempotent';
  end if;
  select count(*) into v_count from public.service_request_deliveries
  where service_request_id=v_request;
  if v_count<>1 then raise exception 'TEST: duplicate service delivery record'; end if;

  -- Expired quotes cannot be accepted, even when their status remains QUOTED.
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  insert into public.service_requests(id,service_id,requester_user_id,status)
  values(v_expired_request,v_service,v_requester,'REQUESTED');
  perform public.admin_update_service_request(
    v_expired_request,'UNDER_REVIEW',null,'Análise inicial do pedido'
  );
  perform public.admin_update_service_request(
    v_expired_request,'QUOTED',900,'Proposta com prazo',
    now()+interval '1 day'
  );
  update public.service_requests set quote_expires_at=now()-interval '1 minute'
  where id=v_expired_request;
  perform set_config('request.jwt.claim.sub',v_requester::text,true);
  begin
    perform public.respond_to_service_request(v_expired_request,'ACCEPT');
    raise exception 'TEST: expired quote was accepted';
  exception when check_violation then
    if sqlerrm<>'SERVICE_REQUEST_QUOTE_EXPIRED' then raise; end if;
  end;
  select count(*) into v_count from public.service_requests
  where id=v_expired_request and status='QUOTED';
  if v_count<>1 then raise exception 'TEST: expired quote changed state'; end if;
end;
$verify_service_request_t05$;


-- The obsolete quote-response path must not remain an alternate public RPC.
do $verify_legacy_quote_rpc$
begin
  if has_function_privilege(
    'authenticated',
    'public.respond_to_service_request_quote(uuid,text)',
    'EXECUTE'
  ) then
    raise exception 'TEST: authenticated can still execute the legacy quote-response RPC';
  end if;
  if has_function_privilege(
    'anon',
    'public.respond_to_service_request_quote(uuid,text)',
    'EXECUTE'
  ) then
    raise exception 'TEST: anon can execute the legacy quote-response RPC';
  end if;
  if not has_function_privilege(
    'authenticated',
    'public.respond_to_service_request(uuid,text)',
    'EXECUTE'
  ) then
    raise exception 'TEST: current requester quote-response RPC lost authenticated access';
  end if;
end;
$verify_legacy_quote_rpc$;
