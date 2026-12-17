-- B8 transversal advertising reconciliation.
-- Forward-only repair: restores missing audit/settlement/metrics objects while
-- preserving F4.05's 24-hour transfer deadline and B8 server-only boundaries.

create table if not exists public.advertising_admin_events (
  id uuid primary key default gen_random_uuid(),
  entity_type text not null check (entity_type in ('BUSINESS_PROMOTION','ADVERTISING_REQUEST')),
  entity_id uuid not null,
  actor_user_id uuid references auth.users(id) on delete set null,
  old_status text not null,
  new_status text not null,
  action_reason text not null check (length(trim(action_reason)) between 8 and 500),
  created_at timestamptz not null default now()
);
create index if not exists advertising_admin_events_entity_created_idx
  on public.advertising_admin_events(entity_type,entity_id,created_at desc);
alter table public.advertising_admin_events enable row level security;
revoke all on public.advertising_admin_events from public,anon,authenticated;
grant select on public.advertising_admin_events to authenticated;
drop policy if exists "advertising admin events super admin read" on public.advertising_admin_events;
create policy "advertising admin events super admin read"
  on public.advertising_admin_events for select to authenticated
  using (exists (
    select 1 from public.platform_members pm
    where pm.user_id=(select auth.uid()) and pm.active=true and pm.role='super_admin'
  ));

create or replace function public.capture_advertising_admin_status_event()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $function$
declare
  v_reason text:=nullif(trim(current_setting('app.advertising_admin_reason',true)),'');
begin
  if new.status is distinct from old.status then
    insert into public.advertising_admin_events(entity_type,entity_id,actor_user_id,old_status,new_status,action_reason)
    values(
      case tg_table_name when 'business_promotions' then 'BUSINESS_PROMOTION' else 'ADVERTISING_REQUEST' end,
      new.id,auth.uid(),old.status::text,new.status::text,
      coalesce(v_reason,'Alteração operacional legada sem justificação capturada')
    );
  end if;
  return new;
end;
$function$;
revoke all on function public.capture_advertising_admin_status_event() from public,anon,authenticated;
drop trigger if exists business_promotion_admin_status_event on public.business_promotions;
create trigger business_promotion_admin_status_event
  after update of status on public.business_promotions
  for each row execute function public.capture_advertising_admin_status_event();
drop trigger if exists advertising_request_admin_status_event on public.advertising_requests;
create trigger advertising_request_admin_status_event
  after update of status on public.advertising_requests
  for each row execute function public.capture_advertising_admin_status_event();

-- F3.81's existing M-Pesa confirmation workflow depends on these mirror
-- fields, but the original migration did not create them in every environment.
-- The immutable confirmation row remains the authoritative settlement evidence.
alter table public.business_promotions
  add column if not exists payment_reference text,
  add column if not exists paid_at timestamptz;

create or replace function public.guard_business_promotion_settlement_evidence()
returns trigger language plpgsql
set search_path=pg_catalog,public,pg_temp
as $guard$
begin
  if old.paid_at is not null and (
    new.payment_reference is distinct from old.payment_reference
    or new.paid_at is distinct from old.paid_at
  ) then
    raise exception 'BUSINESS_PROMOTION_SETTLEMENT_EVIDENCE_IMMUTABLE' using errcode='23514';
  end if;
  return new;
end;
$guard$;
revoke all on function public.guard_business_promotion_settlement_evidence() from public,anon,authenticated;
drop trigger if exists business_promotion_settlement_evidence_guard on public.business_promotions;
create trigger business_promotion_settlement_evidence_guard
  before update on public.business_promotions
  for each row execute function public.guard_business_promotion_settlement_evidence();

alter table public.advertising_requests
  add column if not exists payment_method text,
  add column if not exists payment_reference text,
  add column if not exists paid_amount_mzn numeric(14,2),
  add column if not exists paid_at timestamptz,
  add column if not exists verified_by uuid references auth.users(id) on delete set null,
  add column if not exists bank_transfer_expires_at timestamptz;

alter table public.advertising_requests
  drop constraint if exists advertising_requests_payment_method_check;
alter table public.advertising_requests
  add constraint advertising_requests_payment_method_check
  check (payment_method is null or payment_method in ('MPESA','BANK_TRANSFER','CASH','OTHER'));
alter table public.advertising_requests
  drop constraint if exists advertising_requests_paid_amount_check;
alter table public.advertising_requests
  add constraint advertising_requests_paid_amount_check
  check (paid_amount_mzn is null or paid_amount_mzn > 0);

update public.advertising_requests
set bank_transfer_expires_at=now()+interval '24 hours'
where status='AWAITING_PAYMENT' and bank_transfer_expires_at is null;

create index if not exists advertising_requests_paid_at_idx
  on public.advertising_requests(paid_at desc) where status='PAID';
create index if not exists advertising_requests_bank_transfer_expiry_idx
  on public.advertising_requests(bank_transfer_expires_at)
  where status='AWAITING_PAYMENT' and bank_transfer_expires_at is not null;

create or replace function public.guard_advertising_request_settlement_evidence()
returns trigger language plpgsql
set search_path=pg_catalog,public,pg_temp
as $$
begin
  if old.paid_at is not null and (
    new.payment_method is distinct from old.payment_method
    or new.payment_reference is distinct from old.payment_reference
    or new.paid_amount_mzn is distinct from old.paid_amount_mzn
    or new.paid_at is distinct from old.paid_at
    or new.verified_by is distinct from old.verified_by
  ) then
    raise exception 'ADVERTISING_SETTLEMENT_EVIDENCE_IMMUTABLE' using errcode='23514';
  end if;
  return new;
end;
$$;
revoke all on function public.guard_advertising_request_settlement_evidence() from public,anon,authenticated;
drop trigger if exists advertising_request_settlement_evidence_guard on public.advertising_requests;
create trigger advertising_request_settlement_evidence_guard
  before update on public.advertising_requests
  for each row execute function public.guard_advertising_request_settlement_evidence();

-- Rebuild the complete 7-argument function in one definition. This intentionally
-- retains F4.05 renewal semantics and starts the 24h window on AWAITING_PAYMENT.
create or replace function public.admin_update_advertising_status(
  p_entity_type text,
  p_entity_id uuid,
  p_new_status text,
  p_reason text,
  p_payment_method text default null,
  p_payment_reference text default null,
  p_paid_amount_mzn numeric default null
) returns void
language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $function$
declare
  v_old_status text;
  v_allowed boolean:=false;
  v_reason text:=trim(coalesce(p_reason,''));
  v_reference text:=nullif(trim(coalesce(p_payment_reference,'')),'');
begin
  if auth.uid() is null or not public.is_super_admin() then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  if p_entity_id is null or p_new_status is null or length(v_reason)<8 or length(v_reason)>500 then
    raise exception 'INVALID_ADVERTISING_ADMIN_ACTION' using errcode='22023';
  end if;

  if p_entity_type='BUSINESS_PROMOTION' then
    if p_payment_method is not null or v_reference is not null or p_paid_amount_mzn is not null then
      raise exception 'UNEXPECTED_SETTLEMENT_EVIDENCE' using errcode='22023';
    end if;
    select status::text into v_old_status
    from public.business_promotions where id=p_entity_id for update;
    if not found then raise exception 'ADVERTISING_ENTITY_NOT_FOUND' using errcode='P0002'; end if;
    v_allowed:=case v_old_status
      when 'DRAFT' then p_new_status='PENDING'
      when 'PENDING' then p_new_status in ('ACTIVE','PAUSED','EXPIRED')
      when 'ACTIVE' then p_new_status in ('PAUSED','EXPIRED')
      when 'PAUSED' then p_new_status in ('ACTIVE','EXPIRED')
      else false end;
    if p_new_status='ACTIVE' and not exists(
      select 1 from public.business_promotions bp where bp.id=p_entity_id
      and ((bp.payment_method='CREDITS' and coalesce(bp.credits_charged,0)>0)
        or (bp.payment_method='MPESA' and bp.paid_at is not null))
    ) then raise exception 'ADVERTISING_PAYMENT_NOT_SETTLED' using errcode='23514'; end if;
    if p_new_status='ACTIVE' and not exists(
      select 1 from public.business_promotions bp where bp.id=p_entity_id
      and bp.starts_at is not null and bp.ends_at is not null and bp.ends_at>now()
    ) then raise exception 'ADVERTISING_CAMPAIGN_WINDOW_CLOSED' using errcode='23514'; end if;
    if not v_allowed then raise exception 'INVALID_ADVERTISING_STATUS_TRANSITION' using errcode='23514'; end if;
    perform set_config('app.advertising_admin_reason',v_reason,true);
    update public.business_promotions set status=p_new_status,updated_at=now() where id=p_entity_id;

  elsif p_entity_type='ADVERTISING_REQUEST' then
    select status::text into v_old_status
    from public.advertising_requests where id=p_entity_id for update;
    if not found then raise exception 'ADVERTISING_ENTITY_NOT_FOUND' using errcode='P0002'; end if;
    v_allowed:=case v_old_status
      when 'NEW' then p_new_status in ('CONTACTED','CANCELLED')
      when 'CONTACTED' then p_new_status in ('PROPOSAL','CANCELLED')
      when 'PROPOSAL' then p_new_status in ('AWAITING_PAYMENT','REJECTED','CANCELLED')
      when 'AWAITING_PAYMENT' then p_new_status in ('AWAITING_PAYMENT','PAID','REJECTED','CANCELLED')
      when 'PAID' then p_new_status='APPROVED'
      else false end;
    if not v_allowed then raise exception 'INVALID_ADVERTISING_STATUS_TRANSITION' using errcode='23514'; end if;

    if p_new_status='PAID' then
      if p_payment_method is null or p_payment_method not in ('MPESA','BANK_TRANSFER','CASH','OTHER')
        or v_reference is null or length(v_reference)<4 or length(v_reference)>160
        or p_paid_amount_mzn is null or p_paid_amount_mzn<=0 or p_paid_amount_mzn>=1000000000000 then
        raise exception 'ADVERTISING_REQUEST_SETTLEMENT_EVIDENCE_REQUIRED' using errcode='22023';
      end if;
      if p_payment_method='BANK_TRANSFER' and exists(
        select 1 from public.advertising_requests ar
        where ar.id=p_entity_id
          and (ar.bank_transfer_expires_at is null or ar.bank_transfer_expires_at<=now())
      ) then
        raise exception 'BANK_TRANSFER_CONFIRMATION_EXPIRED' using errcode='23514';
      end if;
    elsif p_payment_method is not null or v_reference is not null or p_paid_amount_mzn is not null then
      raise exception 'UNEXPECTED_SETTLEMENT_EVIDENCE' using errcode='22023';
    end if;

    perform set_config('app.advertising_admin_reason',v_reason,true);
    if p_new_status='PAID' then
      update public.advertising_requests
      set status='PAID',payment_method=p_payment_method,payment_reference=v_reference,
          paid_amount_mzn=p_paid_amount_mzn,paid_at=now(),verified_by=auth.uid(),updated_at=now()
      where id=p_entity_id;
    else
      update public.advertising_requests
      set status=p_new_status,
          bank_transfer_expires_at=case when p_new_status='AWAITING_PAYMENT'
            then now()+interval '24 hours' else bank_transfer_expires_at end,
          updated_at=now()
      where id=p_entity_id;
      if p_new_status='AWAITING_PAYMENT' and v_old_status='AWAITING_PAYMENT' then
        insert into public.advertising_admin_events(entity_type,entity_id,actor_user_id,old_status,new_status,action_reason)
        values('ADVERTISING_REQUEST',p_entity_id,auth.uid(),'AWAITING_PAYMENT','AWAITING_PAYMENT',v_reason);
      end if;
    end if;
  else
    raise exception 'INVALID_ADVERTISING_ENTITY_TYPE' using errcode='22023';
  end if;
end;
$function$;
revoke all on function public.admin_update_advertising_status(text,uuid,text,text,text,text,numeric) from public,anon;
grant execute on function public.admin_update_advertising_status(text,uuid,text,text,text,text,numeric) to authenticated;

-- Restore reason capture on partner campaign status history without relaxing RLS.
alter table public.partner_ad_campaign_status_events add column if not exists action_reason text;

create or replace function public.record_partner_ad_campaign_status_event()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $$
declare
  v_reason text:=nullif(trim(current_setting('app.partner_ad_campaign_reason',true)),'');
begin
  if tg_op='INSERT' then
    insert into public.partner_ad_campaign_status_events(campaign_id,account_id,old_status,new_status,event_type,actor_user_id)
    values(new.id,new.account_id,null,new.status,'CREATED',auth.uid());
    return new;
  end if;
  if old.status is distinct from new.status then
    insert into public.partner_ad_campaign_status_events(
      campaign_id,account_id,old_status,new_status,event_type,actor_user_id,action_reason
    ) values(
      new.id,new.account_id,old.status,new.status,'STATUS_CHANGED',auth.uid(),
      coalesce(v_reason,'Alteração legada sem justificação capturada')
    );
  end if;
  return new;
end;
$$;
revoke all on function public.record_partner_ad_campaign_status_event() from public,anon,authenticated;

drop function if exists public.admin_transition_partner_ad_campaign(uuid,text);
create or replace function public.admin_transition_partner_ad_campaign(
  p_campaign_id uuid,p_new_status text,p_reason text
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $$
declare
  v_actor uuid:=auth.uid();
  v_campaign public.partner_ad_campaigns%rowtype;
  v_payment_status text;
  v_reason text:=trim(coalesce(p_reason,''));
begin
  if v_actor is null or not exists(
    select 1 from public.platform_members pm
    where pm.user_id=v_actor and pm.active=true and pm.role='super_admin'
  ) then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  if p_campaign_id is null or p_new_status not in ('APPROVED','REJECTED','ACTIVE','PAUSED','ENDED')
    or length(v_reason)<8 or length(v_reason)>500 then
    raise exception 'INVALID_PARTNER_CAMPAIGN_STATUS' using errcode='22023';
  end if;
  select * into v_campaign from public.partner_ad_campaigns where id=p_campaign_id for update;
  if not found then raise exception 'CAMPAIGN_NOT_FOUND' using errcode='P0002'; end if;
  select o.status into v_payment_status from public.partner_ad_payment_orders o
    where o.campaign_id=v_campaign.id order by o.created_at desc limit 1;

  if v_campaign.status='REQUESTED' and p_new_status in ('APPROVED','REJECTED') then
    if p_new_status='REJECTED' and v_payment_status in ('PENDING','PAID') then
      raise exception 'CAMPAIGN_PAYMENT_STILL_PENDING' using errcode='23514';
    end if;
  elsif v_campaign.status='APPROVED' and p_new_status='REJECTED' then
    if v_payment_status in ('PENDING','PAID') then raise exception 'CAMPAIGN_PAYMENT_STILL_PENDING' using errcode='23514'; end if;
  elsif v_campaign.status='ACTIVE' and p_new_status='PAUSED' then
    if v_payment_status is distinct from 'PAID' then raise exception 'CAMPAIGN_PAYMENT_NOT_SETTLED' using errcode='23514'; end if;
  elsif v_campaign.status='PAUSED' and p_new_status='ACTIVE' then
    if v_payment_status is distinct from 'PAID' then raise exception 'CAMPAIGN_PAYMENT_NOT_SETTLED' using errcode='23514'; end if;
  elsif v_campaign.status in ('ACTIVE','PAUSED') and p_new_status='ENDED' then
    if v_payment_status is distinct from 'PAID' then raise exception 'CAMPAIGN_PAYMENT_NOT_SETTLED' using errcode='23514'; end if;
    if v_campaign.ends_at is null or v_campaign.ends_at>now() then raise exception 'CAMPAIGN_END_DATE_NOT_REACHED' using errcode='23514'; end if;
  else
    raise exception 'ADMIN_PARTNER_CAMPAIGN_STATUS_TRANSITION_INVALID' using errcode='23514';
  end if;
  perform set_config('app.partner_ad_campaign_reason',v_reason,true);
  update public.partner_ad_campaigns set status=p_new_status,updated_at=now() where id=v_campaign.id;
  return jsonb_build_object('campaign_id',v_campaign.id,'old_status',v_campaign.status,'new_status',p_new_status);
end;
$$;
revoke all on function public.admin_transition_partner_ad_campaign(uuid,text,text) from public,anon;
grant execute on function public.admin_transition_partner_ad_campaign(uuid,text,text) to authenticated;

-- Restore the protected metrics RPC; it validates Super Admin internally.
create index if not exists ad_delivery_campaign_metrics_idx
  on public.ad_delivery_events(campaign_source,campaign_id,event_type,created_at desc);

create or replace function public.admin_advertising_delivery_metrics_f377(
  p_business_campaign_ids uuid[] default '{}',
  p_partner_campaign_ids uuid[] default '{}'
) returns table(
  campaign_source text,campaign_id uuid,impressions_count bigint,clicks_count bigint,last_event_at timestamptz
)
language plpgsql stable security definer
set search_path=pg_catalog,public,pg_temp
as $$
begin
  if auth.uid() is null or not public.is_super_admin() then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  if coalesce(cardinality(p_business_campaign_ids),0)>500
    or coalesce(cardinality(p_partner_campaign_ids),0)>500 then
    raise exception 'TOO_MANY_CAMPAIGN_IDS' using errcode='22023';
  end if;
  return query
  select e.campaign_source,e.campaign_id,
    count(*) filter(where e.event_type='IMPRESSION')::bigint,
    count(*) filter(where e.event_type='CLICK')::bigint,max(e.created_at)
  from public.ad_delivery_events e
  where (e.campaign_source='business' and e.campaign_id=any(coalesce(p_business_campaign_ids,'{}'::uuid[])))
     or (e.campaign_source='partner' and e.campaign_id=any(coalesce(p_partner_campaign_ids,'{}'::uuid[])))
  group by e.campaign_source,e.campaign_id;
end;
$$;
revoke all on function public.admin_advertising_delivery_metrics_f377(uuid[],uuid[]) from public,anon;
grant execute on function public.admin_advertising_delivery_metrics_f377(uuid[],uuid[]) to authenticated;

-- Keep B8 direct-read restrictions intact; privileged reads are server-only.
