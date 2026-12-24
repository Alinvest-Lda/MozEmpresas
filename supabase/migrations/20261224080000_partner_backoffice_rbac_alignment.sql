-- Move operational partner workflows from Super Admin-only to scoped internal roles.
-- Reconciliation includes financial records and therefore requires commercial.manage.
create or replace function public.admin_update_partner_contract_renewal_f363(
  p_contract_id uuid,
  p_renewal_status text,
  p_renewal_due_on date,
  p_renewal_owner_user_id uuid,
  p_renewal_notes text
) returns void
language plpgsql
security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare
  v_before public.partner_contracts%rowtype;
  v_after public.partner_contracts%rowtype;
  v_actor uuid:=auth.uid();
begin
  if v_actor is null or not public.has_platform_permission('partners.contracts.manage') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  if p_renewal_status not in ('NOT_REVIEWED','REVIEW_REQUIRED','IN_PROGRESS','RENEWED','NON_RENEWAL') then
    raise exception 'INVALID_RENEWAL_STATUS' using errcode='22023';
  end if;
  if p_renewal_notes is null or length(trim(p_renewal_notes)) not between 8 and 1000 then
    raise exception 'RENEWAL_REASON_REQUIRED' using errcode='22023';
  end if;
  if p_renewal_status='IN_PROGRESS' and (p_renewal_due_on is null or p_renewal_due_on<current_date) then
    raise exception 'RENEWAL_DUE_DATE_REQUIRED' using errcode='22023';
  end if;
  if p_renewal_owner_user_id is not null and not exists(
    select 1 from public.platform_members pm where pm.user_id=p_renewal_owner_user_id and pm.active=true
  ) then
    raise exception 'RENEWAL_OWNER_NOT_ACTIVE' using errcode='22023';
  end if;

  select * into v_before from public.partner_contracts where id=p_contract_id for update;
  if not found then raise exception 'CONTRACT_NOT_FOUND' using errcode='P0002'; end if;
  if v_before.status not in ('ACTIVE','SUSPENDED') then
    raise exception 'CONTRACT_NOT_RENEWABLE' using errcode='22023';
  end if;

  -- The lifecycle trigger requires the same reason to accompany the state write.
  perform set_config('app.partner_change_reason',trim(p_renewal_notes),true);

  update public.partner_contracts
  set renewal_status=p_renewal_status,
      renewal_due_on=p_renewal_due_on,
      renewal_owner_user_id=p_renewal_owner_user_id,
      renewal_notes=trim(p_renewal_notes),
      updated_at=now()
  where id=p_contract_id
  returning * into v_after;

  insert into public.partner_operational_audit(
    account_id,entity_type,entity_id,action,actor_user_id,before_state,after_state,reason
  ) values (
    v_after.account_id,'CONTRACT',v_after.id,'CONTRACT_RENEWAL_UPDATED',v_actor,
    jsonb_build_object('renewal_status',v_before.renewal_status,'renewal_due_on',v_before.renewal_due_on,
      'renewal_owner_user_id',v_before.renewal_owner_user_id,'renewal_notes',v_before.renewal_notes),
    jsonb_build_object('renewal_status',v_after.renewal_status,'renewal_due_on',v_after.renewal_due_on,
      'renewal_owner_user_id',v_after.renewal_owner_user_id,'renewal_notes',v_after.renewal_notes),
    trim(p_renewal_notes)
  );
end;
$$;
revoke all on function public.admin_update_partner_contract_renewal_f363(uuid,text,date,uuid,text) from public,anon;
grant execute on function public.admin_update_partner_contract_renewal_f363(uuid,text,date,uuid,text) to authenticated;

create or replace function public.admin_partner_execution_renewal_dashboard_f362()
returns jsonb
language plpgsql
security invoker
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_result jsonb;
begin
  if auth.uid() is null or not public.has_platform_permission('partners.manage') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;

  select jsonb_build_object(
    'generated_at',now(),
    'engagements_open',(select count(*) from public.partner_service_engagements e where e.status not in ('DELIVERED','CLOSED','CANCELLED')),
    'engagements_overdue',(select count(*) from public.partner_service_engagements e where e.status not in ('DELIVERED','CLOSED','CANCELLED') and e.due_at<now()),
    'engagements_due_7_days',(select count(*) from public.partner_service_engagements e where e.status not in ('DELIVERED','CLOSED','CANCELLED') and e.due_at>=now() and e.due_at<now()+interval '7 days'),
    'engagements_unassigned',(select count(*) from public.partner_service_engagements e where e.status not in ('DELIVERED','CLOSED','CANCELLED') and e.assigned_commercial_user_id is null and e.assigned_operations_user_id is null),
    'reports_pending',(select count(*) from public.partner_report_deliveries r where r.status in ('DRAFT','READY','FAILED')),
    'contracts_expired_active',(select count(*) from public.partner_contracts c where c.status='ACTIVE' and c.ends_on<current_date),
    'contracts_expiring_30_days',(select count(*) from public.partner_contracts c where c.status='ACTIVE' and c.ends_on between current_date and current_date+30),
    'contracts_expiring_90_days',(select count(*) from public.partner_contracts c where c.status='ACTIVE' and c.ends_on between current_date and current_date+90),
    'renewals_in_progress',(select count(*) from public.partner_contracts c where c.status in ('ACTIVE','SUSPENDED') and c.renewal_status='IN_PROGRESS'),
    'engagements',(select coalesce(jsonb_agg(x.item order by x.sort_at asc),'[]'::jsonb) from (
      select jsonb_build_object(
        'id',e.id,'account_id',e.account_id,'account_name',a.name,'title',e.title,'service_type',e.service_type,
        'status',e.status,'received_at',e.received_at,'due_at',e.due_at,
        'assigned_commercial_user_id',e.assigned_commercial_user_id,
        'assigned_operations_user_id',e.assigned_operations_user_id,
        'days_open',greatest(0,(current_date-e.received_at::date)),
        'days_overdue',case when e.due_at<now() then greatest(0,current_date-e.due_at::date) else 0 end
      ) item,coalesce(e.due_at,'infinity'::timestamptz) sort_at
      from public.partner_service_engagements e join public.partner_accounts a on a.id=e.account_id
      where e.status not in ('DELIVERED','CLOSED','CANCELLED')
      order by coalesce(e.due_at,'infinity'::timestamptz),e.received_at limit 150
    ) x),
    'reports',(select coalesce(jsonb_agg(x.item order by x.created_at asc),'[]'::jsonb) from (
      select jsonb_build_object('id',r.id,'account_id',r.account_id,'account_name',a.name,'title',r.title,
        'status',r.status,'delivery_channel',r.delivery_channel,'recipient_count',cardinality(r.recipient_emails),
        'created_at',r.created_at,'period_end',r.period_end) item,r.created_at
      from public.partner_report_deliveries r join public.partner_accounts a on a.id=r.account_id
      where r.status in ('DRAFT','READY','FAILED')
      order by r.created_at limit 100
    ) x),
    'renewals',(select coalesce(jsonb_agg(x.item order by x.ends_on asc nulls last),'[]'::jsonb) from (
      select jsonb_build_object('id',c.id,'account_id',c.account_id,'account_name',a.name,
        'contract_code',c.contract_code,'title',c.title,'status',c.status,'ends_on',c.ends_on,
        'renewal_status',c.renewal_status,'renewal_due_on',c.renewal_due_on,
        'renewal_owner_user_id',c.renewal_owner_user_id,'renewal_notes',c.renewal_notes,
        'days_to_expiry',case when c.ends_on is null then null else c.ends_on-current_date end
      ) item,c.ends_on
      from public.partner_contracts c join public.partner_accounts a on a.id=c.account_id
      where c.status in ('ACTIVE','SUSPENDED')
        and (c.ends_on<=current_date+90 or c.renewal_status<>'NOT_REVIEWED')
      order by c.ends_on nulls last limit 150
    ) x)
  ) into v_result;
  return v_result;
end;
$$;
revoke all on function public.admin_partner_execution_renewal_dashboard_f362() from public,anon;
grant execute on function public.admin_partner_execution_renewal_dashboard_f362() to authenticated;

create or replace function public.admin_partner_relationship_performance_f364()
returns jsonb language plpgsql security invoker set search_path=pg_catalog,public,auth,pg_temp as $$
declare v_result jsonb;
begin
 if auth.uid() is null or not public.has_platform_permission('partners.view') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
 with m as (
  select a.id account_id,a.name account_name,a.status account_status,a.operating_model,
   coalesce(e.total,0) engagements_total,coalesce(e.completed,0) engagements_completed,coalesce(e.overdue,0) engagements_overdue,
   coalesce(e.unassigned,0) engagements_unassigned,coalesce(e.late,0) engagements_delivered_late,
   coalesce(r.total,0) reports_total,coalesce(r.delivered,0) reports_delivered,coalesce(r.pending,0) reports_pending,coalesce(r.failed,0) reports_failed,
   coalesce(c.expired,0) contracts_expired_active,coalesce(c.expiring30,0) contracts_expiring_30,coalesce(c.expiring90,0) contracts_expiring_90,coalesce(c.active,0) contracts_active,
   coalesce(n.active,0) active_entitlements,coalesce(ad.active,0) active_campaigns
  from public.partner_accounts a
  left join lateral (select count(*) total,count(*) filter(where status in ('DELIVERED','CLOSED')) completed,
   count(*) filter(where status not in ('DELIVERED','CLOSED','CANCELLED') and due_at<now()) overdue,
   count(*) filter(where status not in ('DELIVERED','CLOSED','CANCELLED') and assigned_commercial_user_id is null and assigned_operations_user_id is null) unassigned,
   count(*) filter(where status in ('DELIVERED','CLOSED') and due_at is not null and delivered_at>due_at) late
   from public.partner_service_engagements where account_id=a.id) e on true
  left join lateral (select count(*) total,count(*) filter(where status='DELIVERED') delivered,
   count(*) filter(where status in ('DRAFT','READY')) pending,count(*) filter(where status='FAILED') failed
   from public.partner_report_deliveries where account_id=a.id) r on true
  left join lateral (select count(*) filter(where status='ACTIVE') active,
   count(*) filter(where status='ACTIVE' and ends_on<current_date) expired,
   count(*) filter(where status='ACTIVE' and ends_on between current_date and current_date+30) expiring30,
   count(*) filter(where status='ACTIVE' and ends_on between current_date and current_date+90) expiring90
   from public.partner_contracts where account_id=a.id) c on true
  left join lateral (select count(*) filter(where status='ACTIVE' and (ends_at is null or ends_at>=now())) active from public.partner_entitlements where account_id=a.id) n on true
  left join lateral (select count(*) filter(where status in ('ACTIVE','SCHEDULED') and (ends_at is null or ends_at>=now())) active from public.partner_ad_campaigns where account_id=a.id) ad on true
 ), x as (
  select m.*,case when engagements_total=0 and reports_total=0 and contracts_active=0 and active_entitlements=0 and active_campaigns=0 then 'INSUFFICIENT_DATA'
   when engagements_overdue>0 or contracts_expired_active>0 or reports_failed>0 then 'CRITICAL'
   when reports_pending>0 or contracts_expiring_30>0 or engagements_unassigned>0 then 'FOLLOW_UP' else 'ON_TRACK' end relationship_status,
   jsonb_strip_nulls(jsonb_build_object('overdue_engagements',nullif(engagements_overdue,0),'expired_active_contracts',nullif(contracts_expired_active,0),
    'failed_reports',nullif(reports_failed,0),'pending_reports',nullif(reports_pending,0),'contracts_expiring_30_days',nullif(contracts_expiring_30,0),
    'unassigned_engagements',nullif(engagements_unassigned,0))) risk_signals from m
 )
 select jsonb_build_object('generated_at',now(),'accounts_total',count(*),
  'accounts_critical',count(*) filter(where relationship_status='CRITICAL'),'accounts_follow_up',count(*) filter(where relationship_status='FOLLOW_UP'),
  'accounts_on_track',count(*) filter(where relationship_status='ON_TRACK'),'accounts_insufficient_data',count(*) filter(where relationship_status='INSUFFICIENT_DATA'),
  'accounts',coalesce(jsonb_agg(jsonb_build_object('account_id',account_id,'account_name',account_name,'account_status',account_status,
   'operating_model',operating_model,'relationship_status',relationship_status,'risk_signals',risk_signals,
   'engagements_total',engagements_total,'engagements_completed',engagements_completed,'engagements_overdue',engagements_overdue,
   'engagements_unassigned',engagements_unassigned,'engagements_delivered_late',engagements_delivered_late,
   'engagement_completion_rate',case when engagements_total>0 then round(100.0*engagements_completed/engagements_total,1) end,
   'reports_total',reports_total,'reports_delivered',reports_delivered,'reports_pending',reports_pending,'reports_failed',reports_failed,
   'report_delivery_rate',case when reports_total>0 then round(100.0*reports_delivered/reports_total,1) end,
   'contracts_active',contracts_active,'contracts_expired_active',contracts_expired_active,'contracts_expiring_30',contracts_expiring_30,
   'contracts_expiring_90',contracts_expiring_90,'active_entitlements',active_entitlements,'active_campaigns',active_campaigns)
   order by case relationship_status when 'CRITICAL' then 1 when 'FOLLOW_UP' then 2 when 'INSUFFICIENT_DATA' then 3 else 4 end,account_name),'[]'::jsonb)
 ) into v_result from x;
 return v_result;
end; $$;
revoke all on function public.admin_partner_relationship_performance_f364() from public,anon;
grant execute on function public.admin_partner_relationship_performance_f364() to authenticated;

create or replace function public.admin_partner_operational_reconciliation_f361()
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare
 v_actor uuid:=auth.uid();
 v_result jsonb;
begin
 if v_actor is null or not public.has_platform_permission('commercial.manage') then
   raise exception 'FORBIDDEN' using errcode='42501';
 end if;

 with issue_rows as (
   select 'CONTRACT_PARTNER_NOT_ACTIVE'::text issue_code,'CONTRACT'::text entity_type,
     c.id record_id,c.account_id,
     jsonb_build_object('contract_code',c.contract_code,'partner_status',a.status) details
   from public.partner_contracts c join public.partner_accounts a on a.id=c.account_id
   where c.status='ACTIVE' and a.status<>'ACTIVE'

   union all
   select 'CONTRACT_ACTIVE_MISSING_APPROVAL','CONTRACT',c.id,c.account_id,
     jsonb_build_object('contract_code',c.contract_code,'approved_by',c.approved_by,'approved_at',c.approved_at)
   from public.partner_contracts c
   where c.status='ACTIVE' and (c.approved_by is null or c.approved_at is null)

   union all
   select 'CONTRACT_ACTIVE_MISSING_SIGNED_DOCUMENT','CONTRACT',c.id,c.account_id,
     jsonb_build_object('contract_code',c.contract_code,'signed_document_path',c.signed_document_path)
   from public.partner_contracts c
   where c.status='ACTIVE'
     and c.signed_document_path is null
     and not exists(select 1 from public.partner_documents d
       where d.account_id=c.account_id and d.document_type='SIGNED_CONTRACT'
         and d.parent_type='CONTRACT' and d.parent_id=c.id)

   union all
   select 'CONTRACT_ACTIVE_EXPIRED','CONTRACT',c.id,c.account_id,
     jsonb_build_object('contract_code',c.contract_code,'ends_on',c.ends_on)
   from public.partner_contracts c
   where c.status='ACTIVE' and c.ends_on is not null and c.ends_on<current_date

   union all
   select 'ENGAGEMENT_CONTRACT_PARTNER_MISMATCH','ENGAGEMENT',e.id,e.account_id,
     jsonb_build_object('engagement_title',e.title,'contract_id',e.contract_id)
   from public.partner_service_engagements e
   join public.partner_contracts c on c.id=e.contract_id
   where c.account_id is distinct from e.account_id

   union all
   select 'ENGAGEMENT_CAMPAIGN_PARTNER_MISMATCH','ENGAGEMENT',e.id,e.account_id,
     jsonb_build_object('engagement_title',e.title,'campaign_id',e.campaign_id)
   from public.partner_service_engagements e
   join public.partner_ad_campaigns c on c.id=e.campaign_id
   where c.account_id is distinct from e.account_id

   union all
   select 'ENGAGEMENT_CLOSED_MISSING_TIMESTAMP','ENGAGEMENT',e.id,e.account_id,
     jsonb_build_object('engagement_title',e.title,'status',e.status)
   from public.partner_service_engagements e
   where e.status='CLOSED' and e.closed_at is null

   union all
   select 'ENGAGEMENT_DELIVERED_MISSING_TIMESTAMP','ENGAGEMENT',e.id,e.account_id,
     jsonb_build_object('engagement_title',e.title,'status',e.status)
   from public.partner_service_engagements e
   where e.status='DELIVERED' and e.delivered_at is null

   union all
   select 'REPORT_PARTNER_CONTRACT_MISMATCH','REPORT',r.id,r.account_id,
     jsonb_build_object('title',r.title,'contract_id',r.contract_id)
   from public.partner_report_deliveries r
   join public.partner_contracts c on c.id=r.contract_id
   where c.account_id is distinct from r.account_id

   union all
   select 'REPORT_PARTNER_ENGAGEMENT_MISMATCH','REPORT',r.id,r.account_id,
     jsonb_build_object('title',r.title,'engagement_id',r.engagement_id)
   from public.partner_report_deliveries r
   join public.partner_service_engagements e on e.id=r.engagement_id
   where e.account_id is distinct from r.account_id

   union all
   select 'REPORT_PARTNER_CAMPAIGN_MISMATCH','REPORT',r.id,r.account_id,
     jsonb_build_object('title',r.title,'campaign_id',r.campaign_id)
   from public.partner_report_deliveries r
   join public.partner_ad_campaigns c on c.id=r.campaign_id
   where c.account_id is distinct from r.account_id

   union all
   select 'REPORT_DELIVERED_MISSING_EVIDENCE','REPORT',r.id,r.account_id,
     jsonb_build_object('title',r.title,'channel',r.delivery_channel,'delivered_at',r.delivered_at,
       'delivered_by',r.delivered_by,'delivery_reference',r.delivery_reference)
   from public.partner_report_deliveries r
   where r.status='DELIVERED' and (
     r.delivered_at is null or r.delivered_by is null
     or (r.delivery_channel='EMAIL' and r.delivery_reference is null)
   )

   union all
   select 'REPORT_READY_OR_DELIVERED_MISSING_ASSET','REPORT',r.id,r.account_id,
     jsonb_build_object('title',r.title,'status',r.status,'channel',r.delivery_channel)
   from public.partner_report_deliveries r
   where r.status in ('READY','DELIVERED') and r.storage_path is null and r.external_url is null

   union all
   select 'REPORT_EMAIL_WITHOUT_RECIPIENTS','REPORT',r.id,r.account_id,
     jsonb_build_object('title',r.title,'status',r.status)
   from public.partner_report_deliveries r
   where r.delivery_channel='EMAIL' and r.status in ('READY','DELIVERED')
     and coalesce(cardinality(r.recipient_emails),0)=0

   union all
   select 'CAMPAIGN_CONTRACT_PARTNER_MISMATCH','CAMPAIGN',c.id,c.account_id,
     jsonb_build_object('title',c.title,'contract_id',c.contract_id)
   from public.partner_ad_campaigns c
   join public.partner_contracts p on p.id=c.contract_id
   where p.account_id is distinct from c.account_id

   union all
   select 'ENTITLEMENT_PARTNER_NOT_ACTIVE','ENTITLEMENT',e.id,e.account_id,
     jsonb_build_object('name',e.name,'entitlement_status',e.status,'partner_status',p.status)
   from public.partner_entitlements e join public.partner_accounts p on p.id=e.account_id
   where e.status='ACTIVE' and p.status<>'ACTIVE'

   union all
   select 'PAYMENT_CONTRACT_PARTNER_MISMATCH','PAYMENT',p.id,p.partner_account_id,
     jsonb_build_object('contract_id',p.contract_id,'payment_status',p.status)
   from public.financial_payments p
   join public.partner_contracts c on c.id=p.contract_id
   where p.partner_account_id is not null and c.account_id is distinct from p.partner_account_id

   union all
   select 'PAYMENT_ENGAGEMENT_PARTNER_MISMATCH','PAYMENT',p.id,p.partner_account_id,
     jsonb_build_object('engagement_id',p.engagement_id,'payment_status',p.status)
   from public.financial_payments p
   join public.partner_service_engagements e on e.id=p.engagement_id
   where p.partner_account_id is not null and e.account_id is distinct from p.partner_account_id

   union all
   select 'PAYMENT_DOCUMENT_PARTNER_MISMATCH','PAYMENT',p.id,p.partner_account_id,
     jsonb_build_object('document_id',p.document_id,'payment_status',p.status)
   from public.financial_payments p
   join public.financial_documents d on d.id=p.document_id
   where p.partner_account_id is not null and d.partner_account_id is distinct from p.partner_account_id

   union all
   select 'FINANCIAL_DOCUMENT_CONTRACT_PARTNER_MISMATCH','FINANCIAL_DOCUMENT',d.id,d.partner_account_id,
     jsonb_build_object('document_number',d.document_number,'contract_id',d.contract_id)
   from public.financial_documents d
   join public.partner_contracts c on c.id=d.contract_id
   where d.partner_account_id is not null and c.account_id is distinct from d.partner_account_id

   union all
   select 'FINANCIAL_DOCUMENT_ENGAGEMENT_PARTNER_MISMATCH','FINANCIAL_DOCUMENT',d.id,d.partner_account_id,
     jsonb_build_object('document_number',d.document_number,'engagement_id',d.engagement_id)
   from public.financial_documents d
   join public.partner_service_engagements e on e.id=d.engagement_id
   where d.partner_account_id is not null and e.account_id is distinct from d.partner_account_id

   union all
   select 'FINANCIAL_DOCUMENT_CAMPAIGN_PARTNER_MISMATCH','FINANCIAL_DOCUMENT',d.id,d.partner_account_id,
     jsonb_build_object('document_number',d.document_number,'campaign_id',d.campaign_id)
   from public.financial_documents d
   join public.partner_ad_campaigns c on c.id=d.campaign_id
   where d.partner_account_id is not null and c.account_id is distinct from d.partner_account_id
 )
 select jsonb_build_object(
   'generated_at',now(),
   'contracts_checked',(select count(*) from public.partner_contracts),
   'engagements_checked',(select count(*) from public.partner_service_engagements),
   'reports_checked',(select count(*) from public.partner_report_deliveries),
   'campaigns_checked',(select count(*) from public.partner_ad_campaigns),
   'entitlements_checked',(select count(*) from public.partner_entitlements),
   'partner_payments_checked',(select count(*) from public.financial_payments where partner_account_id is not null),
   'partner_financial_documents_checked',(select count(*) from public.financial_documents where partner_account_id is not null),
   'total_issues',(select count(*) from issue_rows),
   'issue_counts',(select coalesce(jsonb_object_agg(issue_code,n),'{}'::jsonb) from (select issue_code,count(*) n from issue_rows group by issue_code) s),
   'issues',(select coalesce(jsonb_agg(jsonb_build_object(
      'issue_code',issue_code,'entity_type',entity_type,'record_id',record_id,
      'account_id',account_id,'details',details
    ) order by issue_code,record_id),'[]'::jsonb)
    from (select * from issue_rows order by issue_code,record_id limit 250) limited)
 ) into v_result;
 return v_result;
end;
$$;

revoke all on function public.admin_partner_operational_reconciliation_f361() from public,anon;
grant execute on function public.admin_partner_operational_reconciliation_f361() to authenticated,service_role;


-- Internal partner performance can read campaign/entitlement metadata.
drop policy if exists partner_campaigns_backoffice_read on public.partner_ad_campaigns;
create policy partner_campaigns_backoffice_read on public.partner_ad_campaigns
 for select to authenticated using(public.has_platform_permission('partners.view'));

-- Relationship recovery plans are managed by the Partnerships Manager.
drop policy if exists partner_rel_action_superadmin_manage on public.partner_relationship_action_plans;
create policy partner_rel_action_manager_manage on public.partner_relationship_action_plans for all to authenticated
 using(public.has_platform_permission('partners.manage'))
 with check(public.has_platform_permission('partners.manage'));
drop policy if exists partner_rel_action_history_superadmin_read on public.partner_relationship_action_history;
create policy partner_rel_action_history_manager_read on public.partner_relationship_action_history for select to authenticated
 using(public.has_platform_permission('partners.view'));
drop policy if exists partner_rel_action_history_superadmin_insert on public.partner_relationship_action_history;
create policy partner_rel_action_history_manager_insert on public.partner_relationship_action_history for insert to authenticated
 with check(public.has_platform_permission('partners.manage'));


create or replace function public.admin_partner_relationship_action_dashboard_f365() returns jsonb language plpgsql security invoker set search_path=pg_catalog,public,auth,pg_temp as $$ declare v jsonb;begin if auth.uid() is null or not public.has_platform_permission('partners.manage') then raise exception 'FORBIDDEN' using errcode='42501';end if;select jsonb_build_object('actions',coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'account_id',a.account_id,'account_name',p.name,'title',a.title,'details',a.details,'priority',a.priority,'status',a.status,'owner_user_id',a.owner_user_id,'due_at',a.due_at,'decision',a.decision,'resolution_note',a.resolution_note,'created_at',a.created_at,'updated_at',a.updated_at,'history',coalesce(h.history,'[]'::jsonb)) order by case a.priority when 'CRITICAL' then 1 when 'HIGH' then 2 when 'MEDIUM' then 3 else 4 end,a.due_at nulls last,a.created_at desc) from public.partner_relationship_action_plans a join public.partner_accounts p on p.id=a.account_id left join lateral(select jsonb_agg(jsonb_build_object('event_type',x.event_type,'snapshot',x.snapshot,'note',x.note,'occurred_at',x.occurred_at,'actor_user_id',x.actor_user_id) order by x.occurred_at desc) history from public.partner_relationship_action_history x where x.action_id=a.id) h on true),'[]'::jsonb)) into v;return v;end;$$;revoke all on function public.admin_partner_relationship_action_dashboard_f365() from public,anon;grant execute on function public.admin_partner_relationship_action_dashboard_f365() to authenticated;

-- Invitation RPCs belonged exclusively to the retired external portal.
drop function if exists public.partner_access_create(text,text,timestamptz,uuid);
drop function if exists public.partner_access_create(text,text,timestamptz);
drop function if exists public.partner_access_validate(text);
drop function if exists public.partner_access_claim(text,uuid);

-- Internal managers can inspect relationship audit trails, while writes remain trigger-only.
grant select on public.partner_relationship_audit,public.partner_operational_audit to authenticated;
drop policy if exists partner_relationship_audit_backoffice_read on public.partner_relationship_audit;
create policy partner_relationship_audit_backoffice_read on public.partner_relationship_audit
 for select to authenticated using(public.has_platform_permission('partners.view'));
drop policy if exists partner_operational_audit_backoffice_read on public.partner_operational_audit;
create policy partner_operational_audit_backoffice_read on public.partner_operational_audit
 for select to authenticated using(public.has_platform_permission('partners.view'));

drop function if exists public.partner_account_add_manager(text,text);

-- Keep invitation metadata for audit, but permanently remove obsolete token material.
alter table private.partner_access_grants drop column if exists token_hash;
comment on table private.partner_access_grants is
  'Historical metadata for retired external Partner invitations. Claim/validation RPCs are removed; token hashes are not retained.';

-- Six account-scoped read RPCs existed only for the retired external Partner workspace.
drop function if exists public.partner_account_members_list();
drop function if exists public.partner_account_profile();
drop function if exists public.partner_ad_campaign_metrics();
drop function if exists public.partner_ad_campaigns_list();
drop function if exists public.partner_ad_products_list();
drop function if exists public.partner_entitlements_list();

-- Retire partner-user opportunity management and campaign self-service requests.
drop function if exists public.partner_change_opportunity_status_f372(uuid,text);
drop function if exists public.partner_change_application_status_f372(uuid,text);
drop function if exists public.partner_ad_request(uuid,text,text,timestamptz,timestamptz,jsonb);
drop function if exists public.partner_account_context();

-- Partner ad credit checkout and self-service payment-order issuance are retired.
-- Existing payment-order and financial ledger rows remain for reconciliation/audit.
drop function if exists public.admin_update_partner_ad_product_credit_price(uuid,integer);
drop function if exists public.admin_issue_partner_ad_payment(uuid,text,numeric);
drop function if exists public.admin_issue_partner_ad_payment(uuid,text);
alter table public.partner_ad_products drop column if exists credit_price;
