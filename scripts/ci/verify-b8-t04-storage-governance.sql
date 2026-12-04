insert into auth.users(id) values
 ('00000000-0000-4000-8000-000000000001'),
 ('00000000-0000-4000-8000-000000000002'),
 ('00000000-0000-4000-8000-000000000003'),
 ('00000000-0000-4000-8000-000000000004'),
 ('00000000-0000-4000-8000-000000000005'),
 ('00000000-0000-4000-8000-000000000006');
insert into public.platform_members(user_id,active,role)
values
 ('00000000-0000-4000-8000-000000000001',true,'super_admin'),
 ('00000000-0000-4000-8000-000000000005',true,'super_admin'),
 ('00000000-0000-4000-8000-000000000006',false,'super_admin');
insert into public.profiles(id,full_name) values
 ('00000000-0000-4000-8000-000000000002','Titular anterior'),
 ('00000000-0000-4000-8000-000000000003','Novo titular');
insert into public.businesses(id,name)
values ('00000000-0000-4000-8000-000000000010','Empresa de teste');

insert into public.business_admin_audit_log(business_id,action,old_owner_id,new_owner_id,reason)
values
 ('00000000-0000-4000-8000-000000000010','OWNERSHIP_TRANSFERRED','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000003','RAZAO_INTERNA_NAO_PUBLICAR'),
 ('00000000-0000-4000-8000-000000000010','VISIBILITY_CHANGED','00000000-0000-4000-8000-000000000003','00000000-0000-4000-8000-000000000003','RAZAO_INTERNA_NAO_PUBLICAR'),
 ('00000000-0000-4000-8000-000000000010','BUSINESS_ARCHIVED','00000000-0000-4000-8000-000000000003','00000000-0000-4000-8000-000000000003','RAZAO_INTERNA_NAO_PUBLICAR'),
 ('00000000-0000-4000-8000-000000000010','BUSINESS_RESTORED','00000000-0000-4000-8000-000000000003','00000000-0000-4000-8000-000000000003','RAZAO_INTERNA_NAO_PUBLICAR');

do $notifications$
declare v_count integer;
begin
  select count(*) into v_count from public.notifications;
  if v_count <> 5 then raise exception 'Expected five governance notifications, got %', v_count; end if;
  if exists (select 1 from public.notifications where body like '%RAZAO_INTERNA_NAO_PUBLICAR%') then
    raise exception 'Administrative reason leaked into owner notification';
  end if;
  if (select count(*) from public.notifications where user_id='00000000-0000-4000-8000-000000000002') <> 1 then
    raise exception 'Previous owner did not receive exactly one transfer notification';
  end if;
end;
$notifications$;

insert into public.publication_attachments(storage_path)
values ('00000000-0000-4000-8000-000000000020/opportunity/00000000-0000-4000-8000-000000000021/00000000-0000-4000-8000-000000000022-linked.pdf');
insert into public.listing_attachments(storage_path)
values ('00000000-0000-4000-8000-000000000020/00000000-0000-4000-8000-000000000023/00000000-0000-4000-8000-000000000024-linked.pdf');

insert into storage.objects(bucket_id,name,created_at,metadata) values
 ('publication-media','00000000-0000-4000-8000-000000000020/opportunity/00000000-0000-4000-8000-000000000021/00000000-0000-4000-8000-000000000025-orphan.pdf',now()-interval '25 hours','{"size":"1234"}'),
 ('publication-media','00000000-0000-4000-8000-000000000020/opportunity/00000000-0000-4000-8000-000000000021/00000000-0000-4000-8000-000000000022-linked.pdf',now()-interval '25 hours','{"size":"100"}'),
 ('listing-media','00000000-0000-4000-8000-000000000020/00000000-0000-4000-8000-000000000026/00000000-0000-4000-8000-000000000027-orphan.pdf',now()-interval '25 hours','{"size":"4321"}'),
 ('listing-media','00000000-0000-4000-8000-000000000020/00000000-0000-4000-8000-000000000023/00000000-0000-4000-8000-000000000024-linked.pdf',now()-interval '25 hours','{"size":"100"}'),
 ('listing-media','00000000-0000-4000-8000-000000000020/00000000-0000-4000-8000-000000000028/00000000-0000-4000-8000-000000000029-recent.pdf',now()-interval '1 hour','{"size":"50"}');

insert into public.businesses(id,name,owner_id)
values ('00000000-0000-4000-8000-000000000030','Empresa de serviço','00000000-0000-4000-8000-000000000002');
insert into public.business_members(business_id,user_id,role)
values ('00000000-0000-4000-8000-000000000030','00000000-0000-4000-8000-000000000004','operator');
insert into public.service_requests(id,service_id,requester_user_id,requester_business_id,status,requested_price,currency)
values
 ('00000000-0000-4000-8000-000000000031','00000000-0000-4000-8000-000000000032','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000030','QUOTED',15000,'MZN'),
 ('00000000-0000-4000-8000-000000000033','00000000-0000-4000-8000-000000000032','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000030','QUOTED',9000,'MZN');

insert into public.support_tickets(id,user_id,area,subject,status,priority)
values ('00000000-0000-4000-8000-000000000040','00000000-0000-4000-8000-000000000002','Técnico','Pedido de suporte para triagem','OPEN','NORMAL');
drop trigger if exists capture_support_ticket_event_trigger on public.support_tickets;
create trigger capture_support_ticket_event_trigger
after insert or update of status,priority,assigned_to
on public.support_tickets for each row
execute function public.capture_support_ticket_event();

select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',false);
set role authenticated;

do $support_priority$
declare v_count integer;
begin
  perform public.admin_set_support_ticket_priority(
    '00000000-0000-4000-8000-000000000040','URGENT','Impacto operacional elevado'
  );
  if (select priority from public.support_tickets where id='00000000-0000-4000-8000-000000000040') <> 'URGENT' then
    raise exception 'Support priority was not updated';
  end if;
  select count(*) into v_count from public.support_ticket_events
  where ticket_id='00000000-0000-4000-8000-000000000040'
    and event_type='PRIORITY_CHANGED'
    and old_priority='NORMAL' and new_priority='URGENT'
    and action_reason='Impacto operacional elevado';
  if v_count <> 1 then raise exception 'Priority change missing from reasoned support history'; end if;

  begin
    perform public.admin_set_support_ticket_priority(
      '00000000-0000-4000-8000-000000000040','INVALID','Alteração inválida'
    );
    raise exception 'Invalid priority unexpectedly accepted';
  exception when raise_exception then
    if sqlerrm <> 'INVALID_SUPPORT_PRIORITY' then raise; end if;
  end;
end;
$support_priority$;

do $orphans$
declare v_count integer;
begin
  select count(*) into v_count from public.admin_list_publication_storage_orphans(500);
  if v_count <> 2 then raise exception 'Expected two eligible orphan objects, got %', v_count; end if;
end;
$orphans$;

do $rate$
begin
  if public.consume_admin_storage_rate_limit('publication-orphan-scan',2,60) is not true then raise exception 'First rate-limit request should pass'; end if;
  if public.consume_admin_storage_rate_limit('publication-orphan-scan',2,60) is not true then raise exception 'Second rate-limit request should pass'; end if;
  if public.consume_admin_storage_rate_limit('publication-orphan-scan',2,60) is not false then raise exception 'Third rate-limit request should be denied'; end if;
end;
$rate$;

select public.admin_log_publication_attachment_cleanup(
  'publication-media','PUBLICATION_ATTACHMENT_ORPHAN_CLEANUP_REQUESTED',
  array['00000000-0000-4000-8000-000000000020/opportunity/00000000-0000-4000-8000-000000000021/00000000-0000-4000-8000-000000000025-orphan.pdf'],0
);

delete from storage.objects
where bucket_id='publication-media'
  and name='00000000-0000-4000-8000-000000000020/opportunity/00000000-0000-4000-8000-000000000021/00000000-0000-4000-8000-000000000025-orphan.pdf';
delete from storage.objects
where bucket_id='listing-media'
  and name='00000000-0000-4000-8000-000000000020/00000000-0000-4000-8000-000000000026/00000000-0000-4000-8000-000000000027-orphan.pdf';
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000004',false);

do $quote_acceptance$
declare v_result jsonb;
begin
  v_result := public.respond_to_service_request_quote(
    '00000000-0000-4000-8000-000000000031','ACCEPT'
  );
  if v_result->>'status' <> 'ACCEPTED' or v_result->>'already_processed' <> 'false'
    or v_result->>'payment_required_separately' <> 'true' then
    raise exception 'Quote acceptance did not return the expected non-payment outcome: %',v_result;
  end if;

  v_result := public.respond_to_service_request_quote(
    '00000000-0000-4000-8000-000000000031','ACCEPT'
  );
  if v_result->>'already_processed' <> 'true' then
    raise exception 'Repeated quote acceptance was not idempotent: %',v_result;
  end if;

  v_result := public.respond_to_service_request_quote(
    '00000000-0000-4000-8000-000000000033','DECLINE'
  );
  if v_result->>'status' <> 'CANCELLED' then
    raise exception 'Quote decline did not cancel the request: %',v_result;
  end if;
end;
$quote_acceptance$;

select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',false);

do $assignment$
declare v_result jsonb; v_count integer;
begin
  v_result := public.admin_assign_service_request(
    '00000000-0000-4000-8000-000000000031',
    '00000000-0000-4000-8000-000000000005',
    'Atribuição para execução'
  );
  if v_result->>'assigned_to' <> '00000000-0000-4000-8000-000000000005' then
    raise exception 'Service request assignment did not persist: %',v_result;
  end if;

  select count(*) into v_count from public.service_request_admin_events
  where service_request_id='00000000-0000-4000-8000-000000000031'
    and event_type='ASSIGNEE_CHANGED'
    and action_reason='Atribuição para execução';
  if v_count <> 1 then raise exception 'Assignment was not written to immutable admin history'; end if;

  v_result := public.admin_assign_service_request(
    '00000000-0000-4000-8000-000000000031',null,'Remoção por redistribuição'
  );
  if v_result->>'assigned_to' is not null then
    raise exception 'Service request unassignment did not persist';
  end if;

  begin
    perform public.admin_assign_service_request(
      '00000000-0000-4000-8000-000000000031',
      '00000000-0000-4000-8000-000000000006',
      'Responsável inactivo'
    );
    raise exception 'Inactive assignee unexpectedly accepted';
  exception when sqlstate '23514' then
    null;
  end;
end;
$assignment$;

select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000099',false);

do $quote_authorization$
begin
  begin
    perform public.respond_to_service_request_quote(
      '00000000-0000-4000-8000-000000000031','ACCEPT'
    );
    raise exception 'Unauthorized quote response unexpectedly succeeded';
  exception when sqlstate '42501' then
    null;
  end;
end;
$quote_authorization$;

reset role;

do $remaining$
declare v_count integer;
begin
  select count(*) into v_count from storage.objects;
  if v_count <> 3 then raise exception 'Both referenced objects and the recent object should remain; found %', v_count; end if;
  if not exists (
    select 1 from storage.objects
    where bucket_id='listing-media'
      and name like '%00000000-0000-4000-8000-000000000029-recent.pdf'
  ) then raise exception 'Recent object was incorrectly removed'; end if;
  if not exists (
    select 1 from storage.objects
    where bucket_id='publication-media'
      and name like '%00000000-0000-4000-8000-000000000022-linked.pdf'
  ) then raise exception 'Referenced publication attachment was incorrectly removed'; end if;
  if not exists (
    select 1 from storage.objects
    where bucket_id='listing-media'
      and name like '%00000000-0000-4000-8000-000000000024-linked.pdf'
  ) then raise exception 'Referenced listing attachment was incorrectly removed'; end if;
  if (select count(*) from public.audit_logs where action='PUBLICATION_ATTACHMENT_ORPHAN_CLEANUP_REQUESTED') <> 1 then
    raise exception 'Cleanup request was not audited';
  end if;
end;
$remaining$;
