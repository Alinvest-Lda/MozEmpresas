-- Partner cycle: contract, execution, report, invoice and transfer.
--
-- 1. The functions that change the state of contracts, executions and reports
--    existed only in the hosted database, from before the internal roles. They
--    are defined here with the permission each screen already asks for. State
--    rules stay in guard_partner_operational_lifecycle().
-- 2. Six other functions still required a Super Admin, so partnerships and
--    commercial staff were refused on actions their screens offer.
-- 3. The lifecycle check ran as the person editing, who cannot list other staff,
--    so naming someone responsible was always refused outside Super Admin.
-- 4. The contract renewal wrote an audit type the table does not accept, so
--    every renewal failed.
-- 5. A campaign transfer can only be confirmed with its stored proof, but nothing
--    could attach one, so no paid campaign ever went live. The proof is now
--    attached by the commercial staff member who confirms the transfer.
begin;

-- The hosted history accepts a closed list of actions, older than the ones written
-- below and by the document and renewal functions. Accept any named action.
alter table public.partner_operational_audit drop constraint if exists partner_operational_audit_action_check;
alter table public.partner_operational_audit add constraint partner_operational_audit_action_check
  check (length(btrim(action)) between 2 and 80) not valid;

-- The hosted versions may differ in return type, which "create or replace" refuses.
do $block$
declare v_function record;
begin
  for v_function in
    select oid::regprocedure as signature from pg_proc
    where pronamespace='public'::regnamespace
      and proname in ('admin_transition_partner_contract','admin_update_partner_engagement','admin_update_partner_report_delivery')
  loop
    execute 'drop function '||v_function.signature;
  end loop;
end;
$block$;

create function public.admin_transition_partner_contract(
  p_contract_id uuid,p_status text,p_reason text,p_signed_document_path text default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp as $$
declare
  v_actor uuid:=auth.uid();
  v_history bigint;
  v_before public.partner_contracts%rowtype;
  v_after public.partner_contracts%rowtype;
begin
  if v_actor is null or not public.has_platform_permission('partners.contracts.approve') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  if p_reason is null or length(trim(p_reason)) not between 8 and 500 then
    raise exception 'PARTNER_OPERATIONAL_CHANGE_REASON_REQUIRED' using errcode='22023';
  end if;
  select * into v_before from public.partner_contracts where id=p_contract_id for update;
  if not found then raise exception 'CONTRACT_NOT_FOUND' using errcode='P0002'; end if;
  if p_status is null or p_status=v_before.status then
    raise exception 'INVALID_CONTRACT_TRANSITION' using errcode='23514';
  end if;

  select count(*) into v_history from public.partner_operational_audit where entity_id=p_contract_id;
  perform set_config('app.partner_change_reason',trim(p_reason),true);
  update public.partner_contracts set
    status=p_status,
    -- The signed document is fixed when the draft is activated.
    signed_document_path=case when v_before.status='DRAFT' then coalesce(nullif(trim(p_signed_document_path),''),signed_document_path) else signed_document_path end,
    approved_by=case when v_before.status='DRAFT' then v_actor else approved_by end,
    approved_at=case when v_before.status='DRAFT' then now() else approved_at end,
    updated_at=now()
  where id=p_contract_id returning * into v_after;

  -- The hosted database may already have recorded the change through a trigger.
  if (select count(*) from public.partner_operational_audit where entity_id=p_contract_id)=v_history then
    insert into public.partner_operational_audit(account_id,entity_type,entity_id,action,actor_user_id,before_state,after_state,reason)
    values(v_after.account_id,'PARTNER_CONTRACT',v_after.id,'CONTRACT_STATUS_UPDATED',v_actor,to_jsonb(v_before),to_jsonb(v_after),trim(p_reason));
  end if;
  return jsonb_build_object('id',v_after.id,'status_from',v_before.status,'status_to',v_after.status);
end;
$$;

create function public.admin_update_partner_engagement(
  p_engagement_id uuid,p_status text,p_reason text,p_commercial_user_id uuid default null,
  p_operations_user_id uuid default null,p_due_at timestamptz default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp as $$
declare
  v_actor uuid:=auth.uid();
  v_history bigint;
  v_before public.partner_service_engagements%rowtype;
  v_after public.partner_service_engagements%rowtype;
begin
  if v_actor is null or not public.has_platform_permission('partners.manage') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  if p_reason is null or length(trim(p_reason)) not between 8 and 500 then
    raise exception 'PARTNER_OPERATIONAL_CHANGE_REASON_REQUIRED' using errcode='22023';
  end if;
  select * into v_before from public.partner_service_engagements where id=p_engagement_id for update;
  if not found then raise exception 'ENGAGEMENT_NOT_FOUND' using errcode='P0002'; end if;

  select count(*) into v_history from public.partner_operational_audit where entity_id=p_engagement_id;
  perform set_config('app.partner_change_reason',trim(p_reason),true);
  update public.partner_service_engagements set
    status=coalesce(p_status,status),
    assigned_commercial_user_id=p_commercial_user_id,
    assigned_operations_user_id=p_operations_user_id,
    due_at=p_due_at,
    started_at=case when p_status='IN_PROGRESS' then coalesce(started_at,now()) else started_at end,
    -- Work sent back for review is no longer delivered.
    delivered_at=case when p_status='DELIVERED' then coalesce(delivered_at,now()) when p_status='UNDER_REVIEW' then null else delivered_at end,
    closed_at=case when p_status in ('CLOSED','CANCELLED') then now() else closed_at end,
    updated_at=now()
  where id=p_engagement_id returning * into v_after;

  -- The hosted database may already have recorded the change through a trigger.
  if (select count(*) from public.partner_operational_audit where entity_id=p_engagement_id)=v_history then
    insert into public.partner_operational_audit(account_id,entity_type,entity_id,action,actor_user_id,before_state,after_state,reason)
    values(v_after.account_id,'SERVICE_ENGAGEMENT',v_after.id,
      case when v_before.status is distinct from v_after.status then 'ENGAGEMENT_STATUS_UPDATED' else 'ENGAGEMENT_UPDATED' end,
      v_actor,to_jsonb(v_before),to_jsonb(v_after),trim(p_reason));
  end if;
  return jsonb_build_object('id',v_after.id,'status_from',v_before.status,'status_to',v_after.status);
end;
$$;

create function public.admin_update_partner_report_delivery(
  p_report_id uuid,p_status text,p_reason text,p_delivery_reference text default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp as $$
declare
  v_actor uuid:=auth.uid();
  v_history bigint;
  v_before public.partner_report_deliveries%rowtype;
  v_after public.partner_report_deliveries%rowtype;
begin
  if v_actor is null or not public.has_platform_permission('partners.reports.manage') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  if p_reason is null or length(trim(p_reason)) not between 8 and 500 then
    raise exception 'PARTNER_OPERATIONAL_CHANGE_REASON_REQUIRED' using errcode='22023';
  end if;
  select * into v_before from public.partner_report_deliveries where id=p_report_id for update;
  if not found then raise exception 'REPORT_NOT_FOUND' using errcode='P0002'; end if;
  if p_status is null or p_status=v_before.status then
    raise exception 'INVALID_REPORT_TRANSITION' using errcode='23514';
  end if;

  select count(*) into v_history from public.partner_operational_audit where entity_id=p_report_id;
  perform set_config('app.partner_change_reason',trim(p_reason),true);
  update public.partner_report_deliveries set
    status=p_status,
    delivery_reference=coalesce(nullif(trim(p_delivery_reference),''),delivery_reference),
    delivered_at=case when p_status='DELIVERED' then now() else delivered_at end,
    delivered_by=case when p_status='DELIVERED' then v_actor else delivered_by end
  where id=p_report_id returning * into v_after;

  -- The hosted database may already have recorded the change through a trigger.
  if (select count(*) from public.partner_operational_audit where entity_id=p_report_id)=v_history then
    insert into public.partner_operational_audit(account_id,entity_type,entity_id,action,actor_user_id,before_state,after_state,reason)
    values(v_after.account_id,'REPORT_DELIVERY',v_after.id,'REPORT_STATUS_UPDATED',v_actor,to_jsonb(v_before),to_jsonb(v_after),trim(p_reason));
  end if;
  return jsonb_build_object('id',v_after.id,'status_from',v_before.status,'status_to',v_after.status);
end;
$$;

revoke all on function
  public.admin_transition_partner_contract(uuid,text,text,text),
  public.admin_update_partner_engagement(uuid,text,text,uuid,uuid,timestamptz),
  public.admin_update_partner_report_delivery(uuid,text,text,text)
from public,anon;
grant execute on function
  public.admin_transition_partner_contract(uuid,text,text,text),
  public.admin_update_partner_engagement(uuid,text,text,uuid,uuid,timestamptz),
  public.admin_update_partner_report_delivery(uuid,text,text,text)
to authenticated;

-- Same permission as the screen; has_platform_permission() is always true for a Super Admin.
do $block$
declare
  v_target record;
  v_oid oid;
  v_definition text;
begin
  for v_target in select * from (values
    ('admin_create_partner_ad_campaign_bank_transfer','public.has_platform_permission(''partners.campaigns.manage'')'),
    ('admin_issue_partner_invoice','public.has_platform_permission(''commercial.manage'')'),
    ('admin_record_partner_bank_transfer','public.has_platform_permission(''commercial.manage'')'),
    ('admin_confirm_partner_bank_transfer','public.has_platform_permission(''commercial.manage'')'),
    ('partner_relationship_action_history_capture_f365','public.has_platform_permission(''partners.manage'')'),
    -- Runs on executions and campaigns; the write was already authorised by policy or function.
    ('notify_partner_backoffice_assignment','(public.has_platform_permission(''partners.manage'') or public.has_platform_permission(''partners.campaigns.manage'') or public.has_platform_permission(''commercial.manage''))')
  ) as t(name,permission)
  loop
    if not exists(select 1 from pg_proc where pronamespace='public'::regnamespace and proname=v_target.name) then
      raise exception 'PARTNER_FUNCTION_MISSING: %',v_target.name;
    end if;
    for v_oid in select oid from pg_proc where pronamespace='public'::regnamespace and proname=v_target.name loop
      v_definition:=pg_get_functiondef(v_oid);
      if v_definition ~ 'public\.is_super_admin\(\)' then
        execute replace(v_definition,'public.is_super_admin()',v_target.permission);
      elsif v_definition !~ 'has_platform_permission' then
        raise exception 'PARTNER_FUNCTION_WITHOUT_PERMISSION: %',v_target.name;
      end if;
    end loop;
  end loop;

  v_definition:=pg_get_functiondef('public.admin_update_partner_contract_renewal_f363(uuid,text,date,uuid,text)'::regprocedure);
  v_definition:=replace(v_definition,'''CONTRACT'',v_after.id','''PARTNER_CONTRACT'',v_after.id');
  if position('v_history' in v_definition)=0 then
    v_definition:=replace(v_definition,'  v_actor uuid := auth.uid();',E'  v_actor uuid := auth.uid();\n  v_history bigint;');
    v_definition:=replace(v_definition,'  perform set_config(''app.partner_change_reason''',
      E'  select count(*) into v_history from public.partner_operational_audit where entity_id=p_contract_id;\n  perform set_config(''app.partner_change_reason''');
    v_definition:=replace(v_definition,'  insert into public.partner_operational_audit(',
      E'  if (select count(*) from public.partner_operational_audit where entity_id=p_contract_id)<>v_history then return; end if;\n  insert into public.partner_operational_audit(');
  end if;
  execute v_definition;
end;
$block$;

-- Trigger only: it reads staff and partner status and cannot be called directly.
alter function public.guard_partner_operational_lifecycle() security definer;
revoke all on function public.guard_partner_operational_lifecycle() from public,anon,authenticated;

-- One proof per transfer attempt; type and size come from the stored file, not from the caller.
create or replace function public.admin_attach_partner_payment_proof(p_payment_id uuid,p_proof_path text)
returns void language plpgsql security definer set search_path='pg_catalog','public','pg_temp'
as $function$
declare v_actor uuid:=auth.uid(); v_metadata jsonb;
begin
  if v_actor is null or not public.has_platform_permission('commercial.manage') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  select metadata into v_metadata from storage.objects
  where bucket_id='partner-payment-proofs' and name=p_proof_path
    and split_part(name,'/',1)=v_actor::text and split_part(name,'/',2)=p_payment_id::text;
  if not found then raise exception 'PROOF_FILE_NOT_FOUND' using errcode='P0002'; end if;
  update public.partner_ad_payment_orders o
  set proof_path=p_proof_path,proof_submitted_at=now(),proof_submitted_by=v_actor,
      proof_mime_type=v_metadata->>'mimetype',proof_size_bytes=(v_metadata->>'size')::bigint,updated_at=now()
  from public.financial_payments p
  where p.id=p_payment_id and o.financial_payment_id=p.id and o.proof_path is null
    and o.status='PENDING' and p.status='PENDING' and o.payment_method='BANK_TRANSFER';
  if not found then raise exception 'PROOF_NOT_ACCEPTED' using errcode='23514'; end if;
end;
$function$;
revoke all on function public.admin_attach_partner_payment_proof(uuid,text) from public,anon;
grant execute on function public.admin_attach_partner_payment_proof(uuid,text) to authenticated;
commit;
