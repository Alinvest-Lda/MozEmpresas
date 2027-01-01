-- Recurring services renew instead of duplicating, every settled sale leaves a
-- document with both parties' billing details, and customers are warned before
-- something they paid for ends.
set lock_timeout = '10s';
create schema if not exists private;

-- 1. Billing details ---------------------------------------------------------
create table if not exists public.business_billing_profiles(
  business_id uuid primary key references public.businesses(id) on delete cascade,
  legal_name text not null check (length(btrim(legal_name)) between 2 and 200),
  nuit text not null check (nuit ~ '^[0-9]{9}$'),
  address text check (length(address) <= 300),
  email text check (length(email) <= 200),
  updated_at timestamptz not null default now()
);
alter table public.business_billing_profiles enable row level security;
revoke all on public.business_billing_profiles from public, anon, authenticated;
grant select, insert, update on public.business_billing_profiles to authenticated;
grant all on public.business_billing_profiles to service_role;
drop policy if exists "billing profile managers read" on public.business_billing_profiles;
create policy "billing profile managers read" on public.business_billing_profiles for select to authenticated
  using (public.can_operate_business(business_id) or public.has_platform_permission('commercial.manage'));
drop policy if exists "billing profile managers insert" on public.business_billing_profiles;
create policy "billing profile managers insert" on public.business_billing_profiles for insert to authenticated
  with check (public.can_operate_business(business_id));
drop policy if exists "billing profile managers update" on public.business_billing_profiles;
create policy "billing profile managers update" on public.business_billing_profiles for update to authenticated
  using (public.can_operate_business(business_id)) with check (public.can_operate_business(business_id));

create table if not exists public.platform_billing_settings(
  id boolean primary key default true check (id),
  legal_name text not null check (length(btrim(legal_name)) between 2 and 200),
  nuit text not null check (nuit ~ '^[0-9]{9}$'),
  address text check (length(address) <= 300),
  email text check (length(email) <= 200),
  phone text check (length(phone) <= 40),
  -- Wording confirmed by the accountant. The platform never assumes a tax rate.
  tax_note text check (length(tax_note) <= 500),
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);
create index if not exists platform_billing_settings_updated_by_idx on public.platform_billing_settings(updated_by);
alter table public.platform_billing_settings enable row level security;
revoke all on public.platform_billing_settings from public, anon, authenticated;
grant select, insert, update on public.platform_billing_settings to authenticated;
grant all on public.platform_billing_settings to service_role;
drop policy if exists "platform billing staff read" on public.platform_billing_settings;
create policy "platform billing staff read" on public.platform_billing_settings for select to authenticated
  using (public.has_platform_permission('commercial.manage'));
drop policy if exists "platform billing super admin insert" on public.platform_billing_settings;
create policy "platform billing super admin insert" on public.platform_billing_settings for insert to authenticated
  with check (public.is_super_admin() and updated_by = (select auth.uid()));
drop policy if exists "platform billing super admin update" on public.platform_billing_settings;
create policy "platform billing super admin update" on public.platform_billing_settings for update to authenticated
  using (public.is_super_admin()) with check (public.is_super_admin() and updated_by = (select auth.uid()));

-- 2. Renewals ----------------------------------------------------------------
-- Both purchase functions insert a subscription that starts now. When the same
-- service is still running, the paid period is added to its end instead.
create or replace function private.extend_running_service_subscription() returns trigger
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare v_current public.platform_service_subscriptions%rowtype; v_ends timestamptz;
begin
  perform pg_advisory_xact_lock(hashtextextended('service-subscription:'||new.business_id::text||':'||new.service_id::text,0));
  select * into v_current from public.platform_service_subscriptions
  where business_id=new.business_id and service_id=new.service_id and status='ACTIVE' and ends_at>now()
  order by ends_at desc limit 1 for update;
  if not found then return new; end if;
  v_ends := v_current.ends_at + case when new.renewal_period='ANNUAL' then interval '1 year' else interval '1 month' end;
  update public.platform_service_orders
    set starts_at=v_current.ends_at, ends_at=v_ends, renewed_from_order_id=v_current.current_order_id, updated_at=now()
    where id=new.current_order_id;
  update public.platform_service_orders set renewal_status='ACTIVE', updated_at=now()
    where id=v_current.current_order_id and renewal_status='EXPIRING';
  update public.platform_service_subscriptions
    set current_order_id=new.current_order_id, ends_at=v_ends, renewal_period=new.renewal_period, next_renewal_at=v_ends, updated_at=now()
    where id=v_current.id;
  return null;
end $$;
revoke all on function private.extend_running_service_subscription() from public, anon, authenticated;
drop trigger if exists extend_running_service_subscription on public.platform_service_subscriptions;
create trigger extend_running_service_subscription before insert on public.platform_service_subscriptions
  for each row execute function private.extend_running_service_subscription();

-- Refunding one period removes only that period. Earlier and later periods that
-- were paid stay with the customer.
create or replace function private.release_cancelled_service_period() returns trigger
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare v_child uuid; v_unused interval; v_previous public.platform_service_orders%rowtype;
begin
  if new.status<>'CANCELLED' or old.status='CANCELLED' or new.renewal_period is null or new.ends_at is null then return new; end if;
  select id into v_child from public.platform_service_orders where renewed_from_order_id=new.id and status<>'CANCELLED' limit 1;
  if v_child is not null then
    v_unused := greatest(new.ends_at-greatest(new.starts_at,now()), interval '0');
    with recursive later as (
      select id from public.platform_service_orders where id=v_child
      union all select o.id from public.platform_service_orders o join later l on o.renewed_from_order_id=l.id
    ), moved as (
      update public.platform_service_orders o set starts_at=o.starts_at-v_unused, ends_at=o.ends_at-v_unused,
        renewed_from_order_id=case when o.id=v_child then new.renewed_from_order_id else o.renewed_from_order_id end, updated_at=now()
      from later where o.id=later.id returning o.id
    )
    update public.platform_service_subscriptions s set ends_at=s.ends_at-v_unused, next_renewal_at=s.ends_at-v_unused, updated_at=now()
      from moved where s.current_order_id=moved.id and s.status='ACTIVE';
  elsif new.renewed_from_order_id is not null then
    select * into v_previous from public.platform_service_orders where id=new.renewed_from_order_id;
    if found and v_previous.status<>'CANCELLED' and v_previous.ends_at>now() then
      update public.platform_service_subscriptions
        set current_order_id=v_previous.id, ends_at=v_previous.ends_at, renewal_period=v_previous.renewal_period,
            next_renewal_at=v_previous.ends_at, updated_at=now()
        where current_order_id=new.id and status='ACTIVE' and starts_at<v_previous.ends_at;
    end if;
  end if;
  return new;
end $$;
revoke all on function private.release_cancelled_service_period() from public, anon, authenticated;
drop trigger if exists release_cancelled_service_period on public.platform_service_orders;
create trigger release_cancelled_service_period after update of status on public.platform_service_orders
  for each row execute function private.release_cancelled_service_period();

create or replace function public.admin_service_subscriptions(p_limit integer default 500)
returns table(subscription_id uuid,business_id uuid,business_name text,service_id uuid,service_name text,status text,
  starts_at timestamptz,ends_at timestamptz,renewal_period text,amount_mzn numeric,payment_method text,renewals bigint)
language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if not public.has_platform_permission('commercial.manage') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  return query
    select s.id,s.business_id,b.name,s.service_id,p.name,
      case when s.status='ACTIVE' and s.ends_at<=now() then 'EXPIRED' else s.status end,
      s.starts_at,s.ends_at,s.renewal_period,o.amount_mzn,o.payment_method,
      (select count(*) from public.platform_service_orders r where r.business_id=s.business_id and r.service_id=s.service_id
        and r.renewed_from_order_id is not null and r.status<>'CANCELLED')
    from public.platform_service_subscriptions s
    join public.businesses b on b.id=s.business_id
    join public.platform_services p on p.id=s.service_id
    left join public.platform_service_orders o on o.id=s.current_order_id
    order by (s.status='ACTIVE') desc, s.ends_at
    limit greatest(1,least(coalesce(p_limit,500),5000));
end $$;
revoke all on function public.admin_service_subscriptions(integer) from public, anon, authenticated;
grant execute on function public.admin_service_subscriptions(integer) to authenticated, service_role;

-- 3. Documents ---------------------------------------------------------------
-- Names, NUIT and addresses are copied when the document is issued, so later
-- changes never rewrite an issued document.
create or replace function private.complete_financial_document() returns trigger
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare v_customer jsonb; v_issuer jsonb; v_detail jsonb := '{}'::jsonb; v_order record;
begin
  if new.business_id is not null then
    select jsonb_strip_nulls(jsonb_build_object('name',coalesce(p.legal_name,b.name),'nuit',p.nuit,'address',coalesce(p.address,b.location),'email',coalesce(p.email,b.email)))
      into v_customer from public.businesses b left join public.business_billing_profiles p on p.business_id=b.id where b.id=new.business_id;
  else
    select jsonb_strip_nulls(jsonb_build_object('name',coalesce(nullif(btrim(a.legal_name),''),a.name),'nuit',nullif(btrim(a.tax_id),''),
      'address',nullif(concat_ws(', ',nullif(btrim(a.billing_address),''),nullif(btrim(a.billing_city),''),nullif(btrim(a.billing_country),'')),''),'email',a.contact_email)) into v_customer from public.partner_accounts a where a.id=new.partner_account_id;
  end if;
  select jsonb_strip_nulls(jsonb_build_object('name',s.legal_name,'nuit',s.nuit,'address',s.address,'email',s.email,'phone',s.phone,'tax_note',s.tax_note))
    into v_issuer from public.platform_billing_settings s;
  if new.reference_type='PLATFORM_SERVICE_ORDER' then
    select o.*,p.name as service_name into v_order from public.platform_service_orders o join public.platform_services p on p.id=o.service_id where o.id=new.reference_id;
    if found then
      new.due_at := v_order.ends_at;
      v_detail := jsonb_strip_nulls(jsonb_build_object('description',v_order.service_name,'period_start',v_order.starts_at,'period_end',v_order.ends_at,
        'method',v_order.payment_method,'credits',nullif(v_order.credits_charged,0)));
    end if;
  end if;
  new.metadata := v_detail || coalesce(new.metadata,'{}'::jsonb) || jsonb_build_object('customer',coalesce(v_customer,'{}'::jsonb),'issuer',coalesce(v_issuer,'{}'::jsonb));
  return new;
end $$;
revoke all on function private.complete_financial_document() from public, anon, authenticated;
drop trigger if exists complete_financial_document on public.financial_documents;
create trigger complete_financial_document before insert on public.financial_documents
  for each row execute function private.complete_financial_document();

create or replace function private.document_credit_purchase(p_request public.credit_purchase_requests) returns void
language sql security definer set search_path = pg_catalog, public, pg_temp as $$
  insert into public.financial_documents(business_id,user_id,document_type,document_number,status,amount_mzn,currency,reference_type,reference_id,metadata)
  values(p_request.business_id,p_request.requester_user_id,'CREDIT_PURCHASE',
    'CRE-'||to_char(coalesce(p_request.payment_confirmed_at,p_request.updated_at),'YYYYMMDD')||'-'||substr(replace(p_request.id::text,'-',''),1,12),
    'PAID',p_request.amount_mzn,'MZN','CREDIT_PURCHASE_REQUEST',p_request.id,
    jsonb_build_object('description',p_request.credits||' créditos MozEmpresas','method',p_request.payment_method))
  on conflict (document_number) do nothing;
$$;
revoke all on function private.document_credit_purchase(public.credit_purchase_requests) from public, anon, authenticated;
create or replace function private.document_settled_credit_purchase() returns trigger
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if new.status='PAID' and old.status<>'PAID' then perform private.document_credit_purchase(new); end if;
  return new;
end $$;
revoke all on function private.document_settled_credit_purchase() from public, anon, authenticated;
drop trigger if exists document_settled_credit_purchase on public.credit_purchase_requests;
create trigger document_settled_credit_purchase after update of status on public.credit_purchase_requests
  for each row execute function private.document_settled_credit_purchase();

-- Campaigns paid with credits need no second document: the credits were
-- documented when they were bought.
create or replace function private.document_promotion(p_promotion public.business_promotions) returns void
language sql security definer set search_path = pg_catalog, public, pg_temp as $$
  insert into public.financial_documents(business_id,user_id,document_type,document_number,status,amount_mzn,currency,reference_type,reference_id,metadata)
  select p_promotion.business_id,b.owner_id,'AD_PURCHASE',
    'PUB-'||to_char(p_promotion.paid_at,'YYYYMMDD')||'-'||substr(replace(p_promotion.id::text,'-',''),1,12),
    'PAID',p_promotion.price_mzn,coalesce(p_promotion.currency,'MZN'),'BUSINESS_PROMOTION',p_promotion.id,
    jsonb_strip_nulls(jsonb_build_object('description','Publicidade: '||p_promotion.title,'method',p_promotion.payment_method,
      'period_start',p_promotion.starts_at,'period_end',p_promotion.ends_at))
  from public.businesses b where b.id=p_promotion.business_id and b.owner_id is not null and p_promotion.price_mzn is not null
  on conflict (document_number) do nothing;
$$;
revoke all on function private.document_promotion(public.business_promotions) from public, anon, authenticated;
create or replace function private.document_settled_promotion() returns trigger
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if new.paid_at is not null and old.paid_at is null and new.payment_method in ('MPESA','DIRECT') then
    perform private.document_promotion(new);
  end if;
  if new.status='CANCELLED' and old.status<>'CANCELLED' then
    update public.financial_documents set status='VOID',
      metadata=metadata||jsonb_build_object('voided_at',now(),'voided_by',auth.uid(),
        'void_reason',coalesce(nullif(current_setting('app.advertising_admin_reason',true),''),'Campanha cancelada'))
      where reference_type='BUSINESS_PROMOTION' and reference_id=new.id and status in ('PAID','ISSUED');
  end if;
  return new;
end $$;
revoke all on function private.document_settled_promotion() from public, anon, authenticated;
drop trigger if exists document_settled_promotion on public.business_promotions;
create trigger document_settled_promotion after update of paid_at,status on public.business_promotions
  for each row execute function private.document_settled_promotion();

-- Sales settled before this release.
select private.document_credit_purchase(r) from public.credit_purchase_requests r where r.status='PAID';
select private.document_promotion(p) from public.business_promotions p
  where p.paid_at is not null and p.payment_method in ('MPESA','DIRECT') and p.status<>'CANCELLED';

-- 4. Deadline notices --------------------------------------------------------
create table if not exists private.deadline_notices(
  resource_type text not null,
  resource_id uuid not null,
  deadline timestamptz not null,
  days_before smallint not null,
  created_at timestamptz not null default now(),
  primary key(resource_type,resource_id,deadline,days_before)
);
alter table private.deadline_notices enable row level security;
revoke all on private.deadline_notices from public, anon, authenticated;

-- Each threshold is announced once per deadline. When several are due at once,
-- only the closest produces a message.
create or replace function private.announce_deadline(p_type text,p_id uuid,p_business uuid,p_deadline timestamptz,p_thresholds smallint[],p_title text,p_body text)
returns integer language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare v_due smallint; v_new integer;
begin
  select min(t) into v_due from unnest(p_thresholds) t where p_deadline<=now()+make_interval(days=>t);
  if v_due is null then return 0; end if;
  insert into private.deadline_notices(resource_type,resource_id,deadline,days_before) values(p_type,p_id,p_deadline,v_due) on conflict do nothing;
  get diagnostics v_new = row_count;
  if v_new=0 then return 0; end if;
  insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
  select x.user_id,'COMMERCIAL_DEADLINE',p_title,p_body,p_type,p_id from (
    select b.owner_id as user_id from public.businesses b where b.id=p_business
    union select m.user_id from public.business_members m where m.business_id=p_business and m.role in ('owner','admin','operator')
  ) x where x.user_id is not null;
  return 1;
end $$;
revoke all on function private.announce_deadline(text,uuid,uuid,timestamptz,smallint[],text,text) from public, anon, authenticated;

create or replace function public.process_commercial_deadlines() returns jsonb
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare r record; v_notices integer:=0; v_expired integer:=0; v_day text;
begin
  for r in select s.*,p.name from public.platform_service_subscriptions s join public.platform_services p on p.id=s.service_id
    join public.businesses b on b.id=s.business_id and b.archived_at is null
    where s.status='ACTIVE' and s.ends_at<=now()+interval '7 days' order by s.ends_at for update of s skip locked
  loop
    v_day := to_char(r.ends_at at time zone 'Africa/Maputo','DD/MM/YYYY');
    if r.ends_at<=now() then
      update public.platform_service_subscriptions set status='EXPIRED',next_renewal_at=null,updated_at=now() where id=r.id;
      update public.platform_service_orders set renewal_status='EXPIRED',updated_at=now() where id=r.current_order_id and renewal_status in ('ACTIVE','EXPIRING');
      v_expired := v_expired+1;
      v_notices := v_notices+private.announce_deadline('SERVICE_SUBSCRIPTION',r.id,r.business_id,r.ends_at,array[0]::smallint[],
        'Serviço terminado: '||left(r.name,120),'O período pago do serviço "'||left(r.name,120)||'" terminou em '||v_day||'. Pode voltar a contratá-lo em Serviços.');
    else
      update public.platform_service_orders set renewal_status='EXPIRING',updated_at=now() where id=r.current_order_id and renewal_status='ACTIVE';
      v_notices := v_notices+private.announce_deadline('SERVICE_SUBSCRIPTION',r.id,r.business_id,r.ends_at,array[7,1]::smallint[],
        'Serviço a terminar: '||left(r.name,120),'O serviço "'||left(r.name,120)||'" termina em '||v_day||'. Ao renovar antes dessa data, o novo período soma-se ao actual.');
    end if;
  end loop;

  -- Periods that ended and were followed by a renewal.
  update public.platform_service_orders set renewal_status='EXPIRED',updated_at=now()
    where renewal_status in ('ACTIVE','EXPIRING') and ends_at<=now();

  for r in select p.id,p.business_id,p.title,p.ends_at from public.business_promotions p join public.businesses b on b.id=p.business_id and b.archived_at is null
    where p.status='ACTIVE' and p.ends_at>now() and p.ends_at<=now()+interval '2 days' and p.starts_at<now()-interval '1 day'
  loop
    v_notices := v_notices+private.announce_deadline('BUSINESS_PROMOTION',r.id,r.business_id,r.ends_at,array[2]::smallint[],
      'Campanha a terminar','A campanha "'||left(r.title,120)||'" termina em '||to_char(r.ends_at at time zone 'Africa/Maputo','DD/MM/YYYY')||'. Pode repeti-la em Publicidade com as mesmas escolhas.');
  end loop;

  for r in select t.id,t.business_id,t.expires_at,case t.tag_key when 'certified' then 'certificação' else 'verificação' end as label
    from public.business_special_tags t join public.businesses b on b.id=t.business_id and b.archived_at is null
    where t.status='active' and t.tag_key in ('verified','certified') and t.expires_at<=now()+interval '30 days' and t.expires_at>now()-interval '7 days'
  loop
    v_day := to_char(r.expires_at at time zone 'Africa/Maputo','DD/MM/YYYY');
    if r.expires_at<=now() then
      v_notices := v_notices+private.announce_deadline('BUSINESS_TAG',r.id,r.business_id,r.expires_at,array[0]::smallint[],
        'A '||r.label||' da empresa expirou','A '||r.label||' expirou em '||v_day||' e o selo deixou de ser mostrado. Pode pedir uma nova em Verificação e dossiers.');
    else
      v_notices := v_notices+private.announce_deadline('BUSINESS_TAG',r.id,r.business_id,r.expires_at,array[30,7]::smallint[],
        'A '||r.label||' da empresa está a expirar','A '||r.label||' é válida até '||v_day||'. Peça a renovação em Verificação e dossiers para manter o selo.');
    end if;
  end loop;
  return jsonb_build_object('notices',v_notices,'expired',v_expired);
end $$;
revoke all on function public.process_commercial_deadlines() from public, anon, authenticated;
grant execute on function public.process_commercial_deadlines() to service_role;

do $$ begin
  if to_regnamespace('cron') is not null then
    perform cron.unschedule(jobid) from cron.job where jobname='mozempresas-commercial-deadlines';
    perform cron.schedule('mozempresas-commercial-deadlines','7 * * * *','select public.process_commercial_deadlines();');
  end if;
end $$;
