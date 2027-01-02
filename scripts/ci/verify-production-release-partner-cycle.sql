-- The partner cycle works with the history rules and triggers the database has.
\set ON_ERROR_STOP on
begin;
insert into auth.users(id,email) values('d0000000-0000-4000-8000-000000000001','partner-cycle@example.test');
insert into public.profiles(id,full_name) values('d0000000-0000-4000-8000-000000000001','Ciclo') on conflict(id) do nothing;
insert into public.platform_members(user_id,role,active) values('d0000000-0000-4000-8000-000000000001','super_admin',true);
select set_config('request.jwt.claim.sub','d0000000-0000-4000-8000-000000000001',true),
  set_config('request.jwt.claims','{"role":"authenticated","sub":"d0000000-0000-4000-8000-000000000001"}',true),
  set_config('app.partner_change_reason','Ensaio do ciclo de parceiros',true);
do $t$
declare
  v_actor uuid:='d0000000-0000-4000-8000-000000000001';
  v_account uuid; v_contract uuid; v_engagement uuid; v_report uuid; v_id uuid; v_action text; v_step text; v_count bigint;
begin
  insert into public.partner_accounts(name,status) values('Parceiro de ensaio','ACTIVE') returning id into v_account;
  insert into public.partner_contracts(account_id,contract_code,title,contract_type,created_by)
    values(v_account,'ENSAIO-1','Contrato','RETAINER',v_actor) returning id into v_contract;
  insert into public.partner_service_engagements(account_id,service_type,title,created_by)
    values(v_account,'REPORTING','Serviço',v_actor) returning id into v_engagement;
  insert into public.partner_report_deliveries(account_id,title,external_url,created_by)
    values(v_account,'Relatório','https://example.test/relatorio',v_actor) returning id into v_report;
  insert into storage.buckets(id,name) values('partner-documents','partner-documents') on conflict do nothing;
  insert into storage.objects(bucket_id,name) values('partner-documents',v_account||'/contrato.pdf');
  insert into public.partner_documents(account_id,document_type,parent_type,parent_id,title,original_filename,storage_path,mime_type,size_bytes,sha256_hash,uploaded_by)
    values(v_account,'SIGNED_CONTRACT','CONTRACT',v_contract,'Contrato','contrato.pdf',v_account||'/contrato.pdf','application/pdf',10,repeat('a',64),v_actor);
  foreach v_step in array array['contract','renewal','engagement','report'] loop
    v_id:=case v_step when 'engagement' then v_engagement when 'report' then v_report else v_contract end;
    select count(*) into v_count from public.partner_operational_audit where entity_id=v_id;
    case v_step
      when 'contract' then perform public.admin_transition_partner_contract(v_id,'ACTIVE','Ensaio de transição',v_account||'/contrato.pdf');
      when 'renewal' then perform public.admin_update_partner_contract_renewal_f363(v_id,'IN_PROGRESS',current_date+30,null,'Ensaio de renovação');
      when 'engagement' then perform public.admin_update_partner_engagement(v_id,'SCOPING','Ensaio de transição');
      when 'report' then perform public.admin_update_partner_report_delivery(v_id,'READY','Ensaio de transição');
    end case;
    if (select count(*) from public.partner_operational_audit where entity_id=v_id)<>v_count+1 then
      raise exception 'TEST: % must be recorded exactly once (%)',v_step,(select count(*)-v_count from public.partner_operational_audit where entity_id=v_id);
    end if;
  end loop;
  -- Every action the released functions write.
  foreach v_action in array array['CONTRACT_STATUS_UPDATED','CONTRACT_RENEWAL_UPDATED','ENGAGEMENT_STATUS_UPDATED','ENGAGEMENT_UPDATED','REPORT_STATUS_UPDATED','DOCUMENT_UPLOADED'] loop
    insert into public.partner_operational_audit(account_id,entity_type,entity_id,action,actor_user_id,before_state,after_state,reason)
    values(v_account,'PARTNER_CONTRACT',v_contract,v_action,v_actor,null,'{}','Ensaio de vocabulário');
  end loop;
  raise notice 'PRODUCTION_RELEASE_PARTNER_CYCLE_OK';
end $t$;
rollback;
