-- Paid verification, certification and tender dossiers, plus free configuration
-- services for partner, sponsor and owner companies.
--
-- Payment always goes through the existing service-order and wallet functions. A request
-- carries the only payment key its order may use, so one request can never be charged twice.
-- Prices, checklists, validity and the catalogue item behind each service are configured in
-- the back office; nothing is available for purchase until that is done.

insert into public.platform_role_permissions(role,permission) values
  ('operations_manager','trust.review'),
  ('commercial_manager','trust.review')
on conflict (role,permission) do nothing;

-- ---------------------------------------------------------------------------
-- 1. Shared checks
-- ---------------------------------------------------------------------------
create or replace function public.can_operate_business(p_business_id uuid)
returns boolean language sql stable security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
  select auth.uid() is not null and exists(
    select 1 from public.businesses b where b.id=p_business_id and b.archived_at is null
      and (b.owner_id=auth.uid() or exists(select 1 from public.business_members m
        where m.business_id=b.id and m.user_id=auth.uid() and m.role in ('owner','admin','operator'))));
$function$;
revoke all on function public.can_operate_business(uuid) from public,anon;
grant execute on function public.can_operate_business(uuid) to authenticated;

create or replace function public.business_has_active_tag(p_business_id uuid,p_tags text[])
returns boolean language sql stable security definer set search_path=pg_catalog,public,pg_temp
as $function$
  select exists(select 1 from public.business_special_tags t where t.business_id=p_business_id
    and t.tag_key=any(p_tags) and t.status='active' and (t.expires_at is null or t.expires_at>now()));
$function$;
revoke all on function public.business_has_active_tag(uuid,text[]) from public,anon,authenticated;

-- Answers only for companies the caller operates and never says which status applies.
create or replace function public.business_configuration_is_free(p_business_id uuid)
returns boolean language sql stable security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
  select public.can_operate_business(p_business_id)
    and public.business_has_active_tag(p_business_id,array['partner','sponsor','owner']);
$function$;
revoke all on function public.business_configuration_is_free(uuid) from public,anon;
grant execute on function public.business_configuration_is_free(uuid) to authenticated;

drop policy if exists business_special_tags_business_manager_read on public.business_special_tags;
create policy business_special_tags_business_manager_read on public.business_special_tags
for select to authenticated using (tag_key<>'owner' and public.can_operate_business(business_id));
drop policy if exists business_special_tags_staff_read on public.business_special_tags;
create policy business_special_tags_staff_read on public.business_special_tags
for select to authenticated using (tag_key<>'owner' and (select public.has_platform_permission('businesses.view')));

-- ---------------------------------------------------------------------------
-- 2. Configuration
-- ---------------------------------------------------------------------------
create table public.business_trust_settings(
  kind text primary key check(kind in ('VERIFIED','CERTIFIED','DOSSIER')),
  id uuid not null unique default gen_random_uuid(),
  service_id uuid unique references public.platform_services(id) on delete restrict,
  checklist text[] not null default '{}',
  validity_days integer check(validity_days between 1 and 3660),
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);
insert into public.business_trust_settings(kind) values('VERIFIED'),('CERTIFIED'),('DOSSIER');
alter table public.business_trust_settings enable row level security;
revoke all on public.business_trust_settings from public,anon,authenticated;
grant select(kind,id,service_id,checklist,validity_days,updated_at) on public.business_trust_settings to authenticated;
create policy business_trust_settings_read on public.business_trust_settings for select to authenticated using(true);

alter table public.platform_services add column is_configuration boolean not null default false;
alter table public.service_requests add column fee_exempt boolean not null default false;

-- A client could insert a request that already looked accepted, priced or assigned.
revoke insert on public.service_requests from anon,authenticated;
grant insert(service_id,requester_user_id,requester_business_id,notes) on public.service_requests to authenticated;

alter table public.platform_catalogue_audit_log drop constraint platform_catalogue_audit_log_kind_check;
alter table public.platform_catalogue_audit_log add constraint platform_catalogue_audit_log_kind_check
  check(kind in ('SERVICE','CREDIT_PACKAGE','BUSINESS_AD','PARTNER_AD','PLAN','CATEGORY','REPOSITORY_ITEM','REVIEW','TRUST_SETTING'));
create policy "commercial staff read trust settings audit" on public.platform_catalogue_audit_log for select to authenticated
using (kind='TRUST_SETTING' and (select public.has_platform_permission('commercial.manage')));

create or replace function public.admin_save_business_trust_setting(
  p_kind text,p_service_id uuid,p_checklist text[],p_validity_days integer,p_reason text
) returns void language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_old public.business_trust_settings%rowtype; v_new public.business_trust_settings%rowtype; v_items text[]; v_reason text:=btrim(coalesce(p_reason,''));
begin
  if auth.uid() is null or not public.has_platform_permission('commercial.manage') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  select coalesce(array_agg(btrim(item) order by ord),'{}') into v_items
  from unnest(coalesce(p_checklist,'{}')) with ordinality as x(item,ord) where btrim(item)<>'';
  if length(v_reason) not between 8 and 500 or cardinality(v_items)>40
    or exists(select 1 from unnest(v_items) i where length(i)>200)
    or (p_validity_days is not null and p_validity_days not between 1 and 3660)
    or (p_kind='DOSSIER' and p_validity_days is not null) then
    raise exception 'INVALID_TRUST_SETTING' using errcode='22023';
  end if;
  select * into v_old from public.business_trust_settings where kind=p_kind for update;
  if not found then raise exception 'INVALID_TRUST_SETTING' using errcode='22023'; end if;
  -- One payment, one request: recurring and quoted items cannot back these services.
  if p_service_id is not null and not exists(select 1 from public.platform_services s
    where s.id=p_service_id and s.billing='ONE_TIME' and s.price>0 and not s.is_configuration) then
    raise exception 'TRUST_SERVICE_NOT_ELIGIBLE' using errcode='23514';
  end if;
  update public.business_trust_settings set service_id=p_service_id,checklist=v_items,validity_days=p_validity_days,
    updated_by=auth.uid(),updated_at=now() where kind=p_kind returning * into v_new;
  insert into public.platform_catalogue_audit_log(kind,item_id,actor_user_id,action,old_data,new_data,reason)
  values('TRUST_SETTING',v_new.id,auth.uid(),'UPDATED',to_jsonb(v_old),to_jsonb(v_new),v_reason);
end;
$function$;

create or replace function public.admin_set_service_configuration_flag(p_service_id uuid,p_is_configuration boolean,p_reason text)
returns void language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_old public.platform_services%rowtype; v_reason text:=btrim(coalesce(p_reason,''));
begin
  if auth.uid() is null or not public.has_platform_permission('commercial.manage') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  if p_is_configuration is null or length(v_reason) not between 8 and 500 then raise exception 'INVALID_SERVICE' using errcode='22023'; end if;
  select * into v_old from public.platform_services where id=p_service_id for update;
  if not found then raise exception 'CATALOGUE_ITEM_NOT_FOUND' using errcode='P0002'; end if;
  if v_old.is_configuration=p_is_configuration then return; end if;
  if p_is_configuration and exists(select 1 from public.business_trust_settings where service_id=p_service_id) then
    raise exception 'TRUST_SERVICE_NOT_ELIGIBLE' using errcode='23514';
  end if;
  update public.platform_services set is_configuration=p_is_configuration where id=p_service_id;
  insert into public.platform_catalogue_audit_log(kind,item_id,actor_user_id,action,old_data,new_data,reason)
  values('SERVICE',p_service_id,auth.uid(),'UPDATED',to_jsonb(v_old),to_jsonb(v_old)||jsonb_build_object('is_configuration',p_is_configuration),v_reason);
end;
$function$;

-- ---------------------------------------------------------------------------
-- 3. Requests, checklist, private documents and history
-- ---------------------------------------------------------------------------
create table public.business_trust_requests(
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete restrict,
  kind text not null references public.business_trust_settings(kind),
  status text not null default 'AWAITING_PAYMENT' check(status in
    ('AWAITING_PAYMENT','DOCUMENTS_PENDING','UNDER_REVIEW','IN_PREPARATION','IN_REVIEW','APPROVED','DELIVERED','REJECTED','CANCELLED')),
  service_id uuid not null references public.platform_services(id) on delete restrict,
  payment_key uuid not null unique default gen_random_uuid(),
  order_id uuid unique references public.platform_service_orders(id) on delete restrict,
  requested_by uuid not null references auth.users(id) on delete restrict,
  tender_title text check(length(tender_title) between 3 and 200),
  tender_entity text check(length(tender_entity) between 2 and 200),
  tender_reference text check(length(tender_reference)<=120),
  tender_deadline date,
  tender_scope text check(length(tender_scope) between 10 and 3000),
  submission_note text check(length(submission_note)<=1000),
  decision_reason text check(length(decision_reason)<=1000),
  decided_by uuid references auth.users(id) on delete set null,
  decided_at timestamptz,
  valid_until timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check((kind='DOSSIER')=(tender_title is not null and tender_entity is not null and tender_deadline is not null and tender_scope is not null)),
  check(status in ('AWAITING_PAYMENT','CANCELLED') or order_id is not null),
  check((kind='DOSSIER' and status not in ('UNDER_REVIEW','APPROVED','REJECTED')) or (kind<>'DOSSIER' and status not in ('IN_PREPARATION','IN_REVIEW','DELIVERED')))
);
create unique index business_trust_requests_open_status_key on public.business_trust_requests(business_id,kind)
  where kind<>'DOSSIER' and status not in ('APPROVED','REJECTED','CANCELLED');
create unique index business_trust_requests_open_tender_key on public.business_trust_requests(business_id,lower(tender_entity),lower(tender_title))
  where kind='DOSSIER' and status not in ('DELIVERED','CANCELLED');
create index business_trust_requests_queue_idx on public.business_trust_requests(status,kind,updated_at);
create index business_trust_requests_business_idx on public.business_trust_requests(business_id,created_at desc);
create index business_trust_requests_service_idx on public.business_trust_requests(service_id);

create table public.business_trust_checklist_items(
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.business_trust_requests(id) on delete cascade,
  label text not null check(length(label) between 2 and 200),
  not_applicable boolean not null default false,
  position integer not null default 0
);
create index business_trust_checklist_request_idx on public.business_trust_checklist_items(request_id,position);

create table public.business_trust_documents(
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.business_trust_requests(id) on delete restrict,
  business_id uuid not null references public.businesses(id) on delete restrict,
  item_id uuid references public.business_trust_checklist_items(id) on delete set null,
  deliverable boolean not null default false,
  storage_path text not null,
  file_name text not null check(length(file_name) between 1 and 200),
  certificate_issuer text check(length(certificate_issuer) between 2 and 200),
  certificate_reference text check(length(certificate_reference) between 1 and 120),
  certificate_scope text check(length(certificate_scope) between 3 and 500),
  certificate_issued_on date,
  certificate_expires_on date,
  uploaded_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  unique(request_id,storage_path),
  check((certificate_issuer is null)=(certificate_reference is null) and (certificate_issuer is null)=(certificate_scope is null)
    and (certificate_issuer is null)=(certificate_issued_on is null)),
  check(certificate_expires_on is null or certificate_expires_on>certificate_issued_on)
);
create index business_trust_documents_business_idx on public.business_trust_documents(business_id,created_at desc);
create index business_trust_documents_path_idx on public.business_trust_documents(storage_path);

create table public.business_trust_events(
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.business_trust_requests(id) on delete restrict,
  event_type text not null,
  from_status text,
  to_status text,
  actor_user_id uuid references auth.users(id) on delete set null,
  note text,
  created_at timestamptz not null default now()
);
create index business_trust_events_request_idx on public.business_trust_events(request_id,created_at);

alter table public.business_trust_requests enable row level security;
alter table public.business_trust_checklist_items enable row level security;
alter table public.business_trust_documents enable row level security;
alter table public.business_trust_events enable row level security;
revoke all on public.business_trust_requests,public.business_trust_checklist_items,public.business_trust_documents,public.business_trust_events from public,anon,authenticated;
revoke update,delete,truncate on public.business_trust_events from service_role;
grant select on public.business_trust_requests,public.business_trust_checklist_items,public.business_trust_documents,public.business_trust_events to authenticated;

create policy business_trust_requests_read on public.business_trust_requests for select to authenticated
using ((select public.has_platform_permission('trust.review')) or public.can_operate_business(business_id));
create policy business_trust_checklist_read on public.business_trust_checklist_items for select to authenticated
using (exists(select 1 from public.business_trust_requests r where r.id=request_id));
-- Work in progress on a dossier only reaches the company when it is delivered.
create policy business_trust_documents_read on public.business_trust_documents for select to authenticated
using ((select public.has_platform_permission('trust.review')) or (public.can_operate_business(business_id)
  and (not deliverable or exists(select 1 from public.business_trust_requests r where r.id=request_id and r.status='DELIVERED'))));
-- Who opened each document is back-office information.
create policy business_trust_events_read on public.business_trust_events for select to authenticated
using ((select public.has_platform_permission('trust.review')) or (event_type='STATUS'
  and exists(select 1 from public.business_trust_requests r where r.id=request_id and public.can_operate_business(r.business_id))));

-- ---------------------------------------------------------------------------
-- 4. Internal transitions
-- ---------------------------------------------------------------------------
create or replace function public.business_trust_kind_label(p_kind text) returns text language sql immutable set search_path=pg_catalog
as $$ select case p_kind when 'VERIFIED' then 'verificação empresarial' when 'CERTIFIED' then 'certificação empresarial' else 'dossier de concurso' end $$;

create or replace function public.business_trust_move(p_request_id uuid,p_status text,p_actor uuid,p_note text,p_title text,p_body text)
returns void language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_request public.business_trust_requests%rowtype; v_old text;
begin
  select status into v_old from public.business_trust_requests where id=p_request_id for update;
  update public.business_trust_requests set status=p_status,updated_at=now() where id=p_request_id returning * into v_request;
  insert into public.business_trust_events(request_id,event_type,from_status,to_status,actor_user_id,note)
  values(p_request_id,'STATUS',v_old,p_status,p_actor,nullif(btrim(coalesce(p_note,'')),''));
  begin
    if p_status in ('UNDER_REVIEW','IN_PREPARATION') and public.can_operate_business(v_request.business_id) then
      insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
      select m.user_id,'BUSINESS_TRUST',p_title,p_body,'BUSINESS_TRUST_REVIEW',p_request_id
      from public.platform_members m where m.user_id is distinct from p_actor
        and public.platform_member_has_permission(m.user_id,'trust.review');
    elsif p_title is not null then
      insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
      select distinct x.user_id,'BUSINESS_TRUST',p_title,p_body,'BUSINESS_TRUST_REQUEST',p_request_id
      from (select v_request.requested_by user_id union select b.owner_id from public.businesses b where b.id=v_request.business_id) x
      where x.user_id is distinct from p_actor;
    end if;
  exception when others then
    perform public.record_notification_delivery_failure('business-trust','business_trust_move','BUSINESS_TRUST_REQUEST',p_request_id,sqlstate);
  end;
end;
$function$;

create or replace function public.business_trust_write_tag(p_business_id uuid,p_tag text,p_status text,p_reason text,p_actor uuid,p_expires_at timestamptz)
returns uuid language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_id uuid; v_previous text;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_business_id::text||':'||p_tag,0));
  select id,status into v_id,v_previous from public.business_special_tags where business_id=p_business_id and tag_key=p_tag for update;
  if v_id is null then
    insert into public.business_special_tags(business_id,tag_key,status,reason,created_by,updated_by,expires_at)
    values(p_business_id,p_tag,p_status,left(btrim(p_reason),500),p_actor,p_actor,p_expires_at) returning id into v_id;
  else
    update public.business_special_tags set status=p_status,reason=left(btrim(p_reason),500),updated_by=p_actor,updated_at=now(),
      expires_at=case when p_status='active' then p_expires_at else expires_at end where id=v_id;
  end if;
  insert into public.business_special_tag_events(business_id,tag_id,tag_key,previous_status,new_status,reason,actor_user_id)
  values(p_business_id,v_id,p_tag,v_previous,p_status,left(btrim(p_reason),500),p_actor);
  return v_id;
end;
$function$;
revoke all on function public.business_trust_kind_label(text),public.business_trust_move(uuid,text,uuid,text,text,text),
  public.business_trust_write_tag(uuid,text,text,text,uuid,timestamptz) from public,anon,authenticated;

-- Verified and certified can be suspended, revoked or put back, but only a paid and approved
-- request creates them.
create or replace function public.admin_set_business_special_tag(p_business_id uuid,p_tag_key text,p_status text,p_reason text)
returns uuid language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_actor uuid:=auth.uid(); v_valid timestamptz;
begin
  if v_actor is null or not public.is_super_admin() then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  if p_tag_key is null or p_tag_key not in ('partner','sponsor','owner','verified','certified')
    or p_status is null or p_status not in ('active','suspended','revoked')
    or p_reason is null or length(btrim(p_reason)) not between 8 and 500 then
    raise exception 'INVALID_SPECIAL_TAG_INPUT' using errcode='22023';
  end if;
  if not exists(select 1 from public.businesses where id=p_business_id and archived_at is null) then
    raise exception 'BUSINESS_NOT_FOUND' using errcode='P0002';
  end if;
  if p_status='active' and p_tag_key in ('verified','certified') then
    select r.valid_until into v_valid from public.business_trust_requests r
    where r.business_id=p_business_id and r.kind=upper(p_tag_key) and r.status='APPROVED'
      and (r.valid_until is null or r.valid_until>now()) order by r.decided_at desc limit 1;
    if not found then raise exception 'APPROVED_REQUEST_REQUIRED' using errcode='23514'; end if;
  elsif p_status<>'active' and not exists(select 1 from public.business_special_tags where business_id=p_business_id and tag_key=p_tag_key) then
    raise exception 'SPECIAL_TAG_NOT_ASSIGNED' using errcode='P0002';
  end if;
  return public.business_trust_write_tag(p_business_id,p_tag_key,p_status,p_reason,v_actor,v_valid);
end;
$function$;

-- ---------------------------------------------------------------------------
-- 5. Payment link with the existing service orders
-- ---------------------------------------------------------------------------
create or replace function public.guard_trust_service_order() returns trigger
language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_key uuid:=coalesce(new.idempotency_key,new.mpesa_idempotency_key); v_request public.business_trust_requests%rowtype;
begin
  if exists(select 1 from public.platform_services s where s.id=new.service_id and s.is_configuration)
    and public.business_has_active_tag(new.business_id,array['partner','sponsor','owner']) then
    raise exception 'CONFIGURATION_IS_FREE' using errcode='23514';
  end if;
  select * into v_request from public.business_trust_requests where payment_key=v_key for update;
  if not found then
    if exists(select 1 from public.business_trust_settings t where t.service_id=new.service_id) then
      raise exception 'TRUST_REQUEST_REQUIRED' using errcode='23514';
    end if;
    return new;
  end if;
  if v_request.business_id<>new.business_id or v_request.service_id<>new.service_id
    or v_request.status<>'AWAITING_PAYMENT' or v_request.order_id is not null then
    raise exception 'TRUST_REQUEST_NOT_PAYABLE' using errcode='23514';
  end if;
  if v_request.kind='DOSSIER' and not public.business_has_active_tag(new.business_id,array['verified','certified']) then
    raise exception 'TRUST_STATUS_REQUIRED' using errcode='23514';
  end if;
  return new;
end;
$function$;

create or replace function public.apply_trust_service_order() returns trigger
language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_request public.business_trust_requests%rowtype; v_label text;
begin
  if tg_op='INSERT' then
    update public.business_trust_requests set order_id=new.id,updated_at=now()
    where payment_key=coalesce(new.idempotency_key,new.mpesa_idempotency_key) and order_id is null and status='AWAITING_PAYMENT';
  elsif new.status is not distinct from old.status then return new;
  end if;
  select * into v_request from public.business_trust_requests where order_id=new.id for update;
  if not found then return new; end if;
  v_label:=public.business_trust_kind_label(v_request.kind);
  if v_request.status='AWAITING_PAYMENT' and new.status='PAID' then
    perform public.business_trust_move(v_request.id,'DOCUMENTS_PENDING',auth.uid(),'Pagamento confirmado.',
      'Pagamento confirmado','Já pode juntar os documentos do pedido de '||v_label||'.');
  elsif v_request.status='AWAITING_PAYMENT' and new.status in ('CANCELLED','FAILED') then
    -- Nothing was charged: a new attempt needs a new key.
    update public.business_trust_requests set order_id=null,payment_key=gen_random_uuid(),updated_at=now() where id=v_request.id;
    insert into public.business_trust_events(request_id,event_type,actor_user_id,note)
    values(v_request.id,'PAYMENT_VOIDED',auth.uid(),'O pagamento não foi concluído.');
  elsif new.status='CANCELLED' and v_request.status not in ('CANCELLED','AWAITING_PAYMENT') then
    if v_request.status='REJECTED' then
      insert into public.business_trust_events(request_id,event_type,actor_user_id,note)
      values(v_request.id,'PAYMENT_REFUNDED',auth.uid(),'Pagamento devolvido.');
    else
      perform public.business_trust_move(v_request.id,'CANCELLED',auth.uid(),'Pagamento devolvido.',
        'Pedido cancelado','O pagamento foi devolvido e o pedido de '||v_label||' foi cancelado.');
    end if;
  end if;
  return new;
end;
$function$;
revoke all on function public.guard_trust_service_order(),public.apply_trust_service_order() from public,anon,authenticated;
create trigger guard_trust_service_order before insert on public.platform_service_orders
  for each row execute function public.guard_trust_service_order();
create trigger apply_trust_service_order after insert or update of status on public.platform_service_orders
  for each row execute function public.apply_trust_service_order();

-- ---------------------------------------------------------------------------
-- 6. Company side
-- ---------------------------------------------------------------------------
create or replace function public.create_business_trust_request(p_business_id uuid,p_kind text,p_tender jsonb default null)
returns uuid language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_setting public.business_trust_settings%rowtype; v_id uuid; v_deadline date; v_title text:=btrim(coalesce(p_tender->>'title','')); v_entity text:=btrim(coalesce(p_tender->>'entity',''));
begin
  if not public.can_operate_business(p_business_id) then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  select s.* into v_setting from public.business_trust_settings s join public.platform_services p on p.id=s.service_id
  where s.kind=p_kind and p.active and p.price>0;
  if not found then raise exception 'TRUST_SERVICE_NOT_AVAILABLE' using errcode='23514'; end if;
  perform pg_advisory_xact_lock(hashtextextended('trust:'||p_business_id::text||':'||p_kind,0));
  if p_kind='DOSSIER' then
    if not public.business_has_active_tag(p_business_id,array['verified','certified']) then raise exception 'TRUST_STATUS_REQUIRED' using errcode='23514'; end if;
    begin v_deadline:=(p_tender->>'deadline')::date; exception when others then v_deadline:=null; end;
    if length(v_title) not between 3 and 200 or length(v_entity) not between 2 and 200 or v_deadline is null or v_deadline<current_date
      or length(btrim(coalesce(p_tender->>'scope',''))) not between 10 and 3000 or length(coalesce(p_tender->>'reference',''))>120 then
      raise exception 'INVALID_TENDER' using errcode='22023';
    end if;
    select id into v_id from public.business_trust_requests where business_id=p_business_id and kind='DOSSIER'
      and lower(tender_entity)=lower(v_entity) and lower(tender_title)=lower(v_title) and status not in ('DELIVERED','CANCELLED');
  else
    select id into v_id from public.business_trust_requests where business_id=p_business_id and kind=p_kind and status not in ('APPROVED','REJECTED','CANCELLED');
  end if;
  if v_id is not null then return v_id; end if;
  insert into public.business_trust_requests(business_id,kind,service_id,requested_by,tender_title,tender_entity,tender_reference,tender_deadline,tender_scope)
  values(p_business_id,p_kind,v_setting.service_id,auth.uid(),
    case when p_kind='DOSSIER' then v_title end,case when p_kind='DOSSIER' then v_entity end,
    case when p_kind='DOSSIER' then nullif(btrim(coalesce(p_tender->>'reference','')),'') end,v_deadline,
    case when p_kind='DOSSIER' then btrim(p_tender->>'scope') end) returning id into v_id;
  insert into public.business_trust_checklist_items(request_id,label,position)
  select v_id,item,ord from unnest(v_setting.checklist) with ordinality as x(item,ord);
  insert into public.business_trust_events(request_id,event_type,to_status,actor_user_id) values(v_id,'STATUS','AWAITING_PAYMENT',auth.uid());
  return v_id;
end;
$function$;

create or replace function public.cancel_business_trust_request(p_request_id uuid)
returns void language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_request public.business_trust_requests%rowtype;
begin
  select * into v_request from public.business_trust_requests where id=p_request_id for update;
  if not found or not public.can_operate_business(v_request.business_id) then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  if v_request.status<>'AWAITING_PAYMENT' or v_request.order_id is not null then raise exception 'TRUST_REQUEST_NOT_CANCELLABLE' using errcode='23514'; end if;
  perform public.business_trust_move(p_request_id,'CANCELLED',auth.uid(),'Cancelado pela empresa.',null,null);
end;
$function$;

create or replace function public.attach_business_trust_document(
  p_request_id uuid,p_storage_path text,p_file_name text,p_item_id uuid default null,p_certificate jsonb default null
) returns uuid language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_request public.business_trust_requests%rowtype; v_id uuid; v_deliverable boolean; v_cert boolean:=p_certificate is not null;
begin
  select * into v_request from public.business_trust_requests where id=p_request_id for update;
  if not found then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  v_deliverable:=p_storage_path like v_request.business_id::text||'/entregas/%';
  if v_deliverable then
    if not public.has_platform_permission('trust.review') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
    if v_request.kind<>'DOSSIER' or v_request.status not in ('IN_PREPARATION','IN_REVIEW') then raise exception 'TRUST_REQUEST_NOT_EDITABLE' using errcode='23514'; end if;
  else
    if not public.can_operate_business(v_request.business_id) then raise exception 'FORBIDDEN' using errcode='42501'; end if;
    if v_request.status<>'DOCUMENTS_PENDING' then raise exception 'TRUST_REQUEST_NOT_EDITABLE' using errcode='23514'; end if;
  end if;
  if p_storage_path is null or p_storage_path not like v_request.business_id::text||'/%'
    or not exists(select 1 from storage.objects o where o.bucket_id='business-trust' and o.name=p_storage_path)
    or (p_item_id is not null and not exists(select 1 from public.business_trust_checklist_items i where i.id=p_item_id and i.request_id=p_request_id))
    or (v_cert and (v_request.kind<>'CERTIFIED' or v_deliverable))
    or (select count(*) from public.business_trust_documents where request_id=p_request_id)>=60 then
    raise exception 'INVALID_TRUST_DOCUMENT' using errcode='22023';
  end if;
  begin
    insert into public.business_trust_documents(request_id,business_id,item_id,deliverable,storage_path,file_name,uploaded_by,
      certificate_issuer,certificate_reference,certificate_scope,certificate_issued_on,certificate_expires_on)
    values(p_request_id,v_request.business_id,p_item_id,v_deliverable,p_storage_path,btrim(p_file_name),auth.uid(),
      btrim(p_certificate->>'issuer'),btrim(p_certificate->>'reference'),btrim(p_certificate->>'scope'),
      nullif(p_certificate->>'issued_on','')::date,nullif(p_certificate->>'expires_on','')::date) returning id into v_id;
  exception when check_violation or invalid_datetime_format or datetime_field_overflow or unique_violation then
    raise exception 'INVALID_TRUST_DOCUMENT' using errcode='22023';
  end;
  if v_cert and not exists(select 1 from public.business_trust_documents where id=v_id and certificate_issuer is not null and certificate_issued_on<=current_date) then
    raise exception 'INVALID_TRUST_DOCUMENT' using errcode='22023';
  end if;
  insert into public.business_trust_events(request_id,event_type,actor_user_id,note)
  values(p_request_id,case when v_deliverable then 'DELIVERABLE_ADDED' else 'DOCUMENT_ADDED' end,auth.uid(),btrim(p_file_name));
  return v_id;
end;
$function$;

-- Returns the stored file to delete, or null while another request still uses it.
create or replace function public.remove_business_trust_document(p_document_id uuid)
returns text language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_doc public.business_trust_documents%rowtype; v_status text;
begin
  select d.* into v_doc from public.business_trust_documents d where d.id=p_document_id;
  if not found then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  select status into v_status from public.business_trust_requests where id=v_doc.request_id for update;
  if v_doc.deliverable then
    if not public.has_platform_permission('trust.review') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
    if v_status not in ('IN_PREPARATION','IN_REVIEW') then raise exception 'TRUST_REQUEST_NOT_EDITABLE' using errcode='23514'; end if;
  else
    if not public.can_operate_business(v_doc.business_id) then raise exception 'FORBIDDEN' using errcode='42501'; end if;
    if v_status<>'DOCUMENTS_PENDING' then raise exception 'TRUST_REQUEST_NOT_EDITABLE' using errcode='23514'; end if;
  end if;
  delete from public.business_trust_documents where id=p_document_id;
  insert into public.business_trust_events(request_id,event_type,actor_user_id,note)
  values(v_doc.request_id,'DOCUMENT_REMOVED',auth.uid(),v_doc.file_name);
  if exists(select 1 from public.business_trust_documents where storage_path=v_doc.storage_path) then return null; end if;
  return v_doc.storage_path;
end;
$function$;

create or replace function public.submit_business_trust_request(p_request_id uuid,p_note text default null)
returns void language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_request public.business_trust_requests%rowtype; v_note text:=btrim(coalesce(p_note,'')); v_name text;
begin
  select * into v_request from public.business_trust_requests where id=p_request_id for update;
  if not found or not public.can_operate_business(v_request.business_id) then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  if v_request.status<>'DOCUMENTS_PENDING' then raise exception 'TRUST_REQUEST_NOT_EDITABLE' using errcode='23514'; end if;
  if length(v_note)>1000 or not exists(select 1 from public.business_trust_documents where request_id=p_request_id and not deliverable) then
    raise exception 'TRUST_DOCUMENTS_REQUIRED' using errcode='23514';
  end if;
  if v_request.kind='CERTIFIED' and not exists(select 1 from public.business_trust_documents where request_id=p_request_id and certificate_issuer is not null) then
    raise exception 'CERTIFICATE_REQUIRED' using errcode='23514';
  end if;
  -- A missing document may be sent for review only with an explanation.
  if length(v_note)<10 and exists(select 1 from public.business_trust_checklist_items i where i.request_id=p_request_id and not i.not_applicable
    and not exists(select 1 from public.business_trust_documents d where d.item_id=i.id)) then
    raise exception 'CHECKLIST_INCOMPLETE' using errcode='23514';
  end if;
  select name into v_name from public.businesses where id=v_request.business_id;
  update public.business_trust_requests set submission_note=nullif(v_note,''),decision_reason=null where id=p_request_id;
  perform public.business_trust_move(p_request_id,case when v_request.kind='DOSSIER' then 'IN_PREPARATION' else 'UNDER_REVIEW' end,auth.uid(),v_note,
    'Pedido pronto para análise',v_name||' enviou os documentos do pedido de '||public.business_trust_kind_label(v_request.kind)||'.');
end;
$function$;

-- Every opening is recorded before the signed link is issued.
create or replace function public.open_business_trust_document(p_document_id uuid)
returns text language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_doc public.business_trust_documents%rowtype; v_status text;
begin
  select * into v_doc from public.business_trust_documents where id=p_document_id;
  select status into v_status from public.business_trust_requests where id=v_doc.request_id;
  if v_doc.id is null or not (public.has_platform_permission('trust.review')
    or (public.can_operate_business(v_doc.business_id) and (not v_doc.deliverable or v_status='DELIVERED'))) then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  insert into public.business_trust_events(request_id,event_type,actor_user_id,note)
  values(v_doc.request_id,'DOCUMENT_OPENED',auth.uid(),v_doc.file_name);
  return v_doc.storage_path;
end;
$function$;

create or replace function public.request_free_configuration_service(p_service_id uuid,p_business_id uuid,p_notes text)
returns uuid language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_id uuid; v_name text; v_notes text:=btrim(coalesce(p_notes,''));
begin
  if not public.can_operate_business(p_business_id) then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  select name into v_name from public.platform_services where id=p_service_id and active and is_configuration;
  if not found or not public.business_configuration_is_free(p_business_id) then raise exception 'CONFIGURATION_NOT_FREE' using errcode='42501'; end if;
  if length(v_notes) not between 10 and 2000 then raise exception 'INVALID_SERVICE_NOTES' using errcode='22023'; end if;
  perform pg_advisory_xact_lock(hashtextextended('free:'||p_business_id::text||':'||p_service_id::text,0));
  select id into v_id from public.service_requests where service_id=p_service_id and requester_business_id=p_business_id
    and fee_exempt and status not in ('COMPLETED','CANCELLED');
  if v_id is not null then return v_id; end if;
  -- No price to agree, so the request goes straight to assignment and execution.
  insert into public.service_requests(service_id,requester_user_id,requester_business_id,status,notes,fee_exempt)
  values(p_service_id,auth.uid(),p_business_id,'ACCEPTED',v_notes,true) returning id into v_id;
  begin
    insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
    select m.user_id,'SERVICE_REQUEST','Serviço de configuração sem custo',v_name||' aguarda atribuição.','SERVICE_REQUEST',v_id
    from public.platform_members m where m.active and m.role='super_admin' and m.user_id<>auth.uid();
  exception when others then
    perform public.record_notification_delivery_failure('services','request_free_configuration_service','SERVICE_REQUEST',v_id,sqlstate);
  end;
  return v_id;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 7. Back office
-- ---------------------------------------------------------------------------
create or replace function public.admin_decide_business_trust_request(p_request_id uuid,p_action text,p_reason text,p_valid_until date default null)
returns void language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare
  v_request public.business_trust_requests%rowtype; v_actor uuid:=auth.uid(); v_reason text:=btrim(coalesce(p_reason,''));
  v_label text; v_days integer; v_valid timestamptz; v_cert_limit date;
begin
  if v_actor is null or not public.has_platform_permission('trust.review') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  if length(v_reason) not between 8 and 1000 then raise exception 'INVALID_TRUST_DECISION' using errcode='22023'; end if;
  select * into v_request from public.business_trust_requests where id=p_request_id for update;
  if not found then raise exception 'TRUST_REQUEST_NOT_FOUND' using errcode='P0002'; end if;
  if public.can_operate_business(v_request.business_id) then raise exception 'SELF_REVIEW_NOT_ALLOWED' using errcode='42501'; end if;
  if not exists(select 1 from public.businesses where id=v_request.business_id and archived_at is null) then raise exception 'BUSINESS_NOT_FOUND' using errcode='P0002'; end if;
  if not exists(select 1 from public.platform_service_orders o where o.id=v_request.order_id and o.status in ('PAID','PROCESSING')) then
    raise exception 'TRUST_PAYMENT_REQUIRED' using errcode='23514';
  end if;
  if not coalesce(case v_request.status
    when 'UNDER_REVIEW' then p_action in ('REQUEST_DOCUMENTS','APPROVE','REJECT')
    when 'IN_PREPARATION' then p_action in ('REQUEST_DOCUMENTS','REVIEW')
    when 'IN_REVIEW' then p_action in ('PREPARE','DELIVER') else false end,false) then
    raise exception 'INVALID_TRUST_TRANSITION' using errcode='23514';
  end if;
  v_label:=public.business_trust_kind_label(v_request.kind);

  if p_action='REQUEST_DOCUMENTS' then
    update public.business_trust_requests set decision_reason=v_reason where id=p_request_id;
    perform public.business_trust_move(p_request_id,'DOCUMENTS_PENDING',v_actor,v_reason,'São necessários mais documentos','Pedido de '||v_label||': '||v_reason);
  elsif p_action='REVIEW' then
    if not exists(select 1 from public.business_trust_documents where request_id=p_request_id and deliverable) then raise exception 'DELIVERABLE_REQUIRED' using errcode='23514'; end if;
    perform public.business_trust_move(p_request_id,'IN_REVIEW',v_actor,v_reason,'Dossier em revisão final','O dossier para '||v_request.tender_title||' está em revisão final.');
  elsif p_action='PREPARE' then
    perform public.business_trust_move(p_request_id,'IN_PREPARATION',v_actor,v_reason,null,null);
  elsif p_action='REJECT' then
    update public.business_trust_requests set decision_reason=v_reason,decided_by=v_actor,decided_at=now() where id=p_request_id;
    perform public.business_trust_move(p_request_id,'REJECTED',v_actor,v_reason,'Pedido não aprovado','Pedido de '||v_label||': '||v_reason);
  elsif p_action='DELIVER' then
    if not exists(select 1 from public.business_trust_documents where request_id=p_request_id and deliverable) then raise exception 'DELIVERABLE_REQUIRED' using errcode='23514'; end if;
    update public.business_trust_requests set decision_reason=v_reason,decided_by=v_actor,decided_at=now() where id=p_request_id;
    perform public.business_trust_move(p_request_id,'DELIVERED',v_actor,v_reason,'Dossier entregue','O dossier para '||v_request.tender_title||' está disponível para descarregar.');
    update public.platform_service_orders set status='COMPLETED',updated_at=now() where id=v_request.order_id;
  else
    if v_request.kind='CERTIFIED' then
      select max(coalesce(d.certificate_expires_on,'infinity'::date)) into v_cert_limit from public.business_trust_documents d
      where d.request_id=p_request_id and d.certificate_issuer is not null and (d.certificate_expires_on is null or d.certificate_expires_on>current_date);
      if v_cert_limit is null then raise exception 'CERTIFICATE_REQUIRED' using errcode='23514'; end if;
    end if;
    select validity_days into v_days from public.business_trust_settings where kind=v_request.kind;
    v_valid:=coalesce((p_valid_until+1)::timestamp at time zone 'Africa/Maputo',now()+make_interval(days=>v_days));
    if v_cert_limit is not null and v_cert_limit<>'infinity'::date then
      v_valid:=least(coalesce(v_valid,'infinity'::timestamptz),(v_cert_limit+1)::timestamp at time zone 'Africa/Maputo');
    end if;
    if v_valid<=now() then raise exception 'INVALID_TRUST_DECISION' using errcode='22023'; end if;
    update public.business_trust_requests set decision_reason=v_reason,decided_by=v_actor,decided_at=now(),valid_until=v_valid where id=p_request_id;
    perform public.business_trust_write_tag(v_request.business_id,lower(v_request.kind),'active',v_reason,v_actor,v_valid);
    perform public.business_trust_move(p_request_id,'APPROVED',v_actor,v_reason,
      case v_request.kind when 'VERIFIED' then 'Empresa verificada' else 'Empresa certificada' end,
      'O pedido de '||v_label||' foi aprovado'||case when v_valid is null then '.' else ' até '||to_char(v_valid at time zone 'Africa/Maputo'-interval '1 second','DD/MM/YYYY')||'.' end);
    -- The service was carried out, so the payment stops being reversible.
    update public.platform_service_orders set status='COMPLETED',updated_at=now() where id=v_request.order_id;
  end if;
end;
$function$;

create or replace function public.admin_save_business_trust_item(p_request_id uuid,p_item_id uuid,p_label text,p_not_applicable boolean)
returns void language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_status text; v_label text:=btrim(coalesce(p_label,'')); v_business uuid;
begin
  if auth.uid() is null or not public.has_platform_permission('trust.review') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  select status,business_id into v_status,v_business from public.business_trust_requests where id=p_request_id for update;
  if public.can_operate_business(v_business) then raise exception 'SELF_REVIEW_NOT_ALLOWED' using errcode='42501'; end if;
  if v_status is null or v_status not in ('DOCUMENTS_PENDING','UNDER_REVIEW','IN_PREPARATION','IN_REVIEW') then raise exception 'TRUST_REQUEST_NOT_EDITABLE' using errcode='23514'; end if;
  if p_item_id is null then
    if length(v_label) not between 2 and 200 or (select count(*) from public.business_trust_checklist_items where request_id=p_request_id)>=60 then
      raise exception 'INVALID_TRUST_ITEM' using errcode='22023';
    end if;
    insert into public.business_trust_checklist_items(request_id,label,position)
    select p_request_id,v_label,coalesce(max(position),0)+1 from public.business_trust_checklist_items where request_id=p_request_id;
  else
    update public.business_trust_checklist_items set not_applicable=coalesce(p_not_applicable,false) where id=p_item_id and request_id=p_request_id returning label into v_label;
    if not found then raise exception 'INVALID_TRUST_ITEM' using errcode='22023'; end if;
  end if;
  insert into public.business_trust_events(request_id,event_type,actor_user_id,note)
  values(p_request_id,'CHECKLIST_CHANGED',auth.uid(),v_label||case when p_item_id is null then ' (acrescentado)' when p_not_applicable then ' (não aplicável)' else ' (necessário)' end);
end;
$function$;

create or replace function public.admin_business_trust_summary()
returns table(kind text,open_requests bigint,to_handle bigint,completed bigint,revenue_mzn numeric)
language plpgsql stable security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
begin
  if auth.uid() is null or not public.has_platform_permission('trust.review') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  return query select s.kind,
    count(r.id) filter(where r.status not in ('APPROVED','DELIVERED','REJECTED','CANCELLED')),
    count(r.id) filter(where r.status in ('UNDER_REVIEW','IN_PREPARATION','IN_REVIEW')),
    count(r.id) filter(where r.status in ('APPROVED','DELIVERED')),
    coalesce(sum(o.amount_mzn) filter(where o.status in ('PAID','PROCESSING','COMPLETED')),0)
  from public.business_trust_settings s left join public.business_trust_requests r on r.kind=s.kind
  left join public.platform_service_orders o on o.id=r.order_id group by s.kind;
end;
$function$;

-- Reviewers confirm the payment without gaining access to the rest of the company's finances.
create or replace function public.admin_business_trust_payment(p_request_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
begin
  if auth.uid() is null or not public.has_platform_permission('trust.review') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  return (select jsonb_build_object('status',o.status,'amount_mzn',o.amount_mzn,'payment_method',o.payment_method,'created_at',o.created_at)
    from public.business_trust_requests r join public.platform_service_orders o on o.id=r.order_id where r.id=p_request_id);
end;
$function$;

do $grants$
declare f text;
begin
  foreach f in array array[
    'admin_save_business_trust_setting(text,uuid,text[],integer,text)','admin_set_service_configuration_flag(uuid,boolean,text)',
    'admin_set_business_special_tag(uuid,text,text,text)','create_business_trust_request(uuid,text,jsonb)',
    'cancel_business_trust_request(uuid)','attach_business_trust_document(uuid,text,text,uuid,jsonb)','remove_business_trust_document(uuid)',
    'submit_business_trust_request(uuid,text)','open_business_trust_document(uuid)','request_free_configuration_service(uuid,uuid,text)',
    'admin_decide_business_trust_request(uuid,text,text,date)','admin_save_business_trust_item(uuid,uuid,text,boolean)','admin_business_trust_summary()',
    'admin_business_trust_payment(uuid)'
  ] loop
    execute 'revoke all on function public.'||f||' from public,anon';
    execute 'grant execute on function public.'||f||' to authenticated';
  end loop;
end;
$grants$;

-- ---------------------------------------------------------------------------
-- 8. Private storage: <business>/<file> from the company, <business>/entregas/<file> from staff
-- ---------------------------------------------------------------------------
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('business-trust','business-trust',false,20971520,
  array['application/pdf','image/jpeg','image/png','application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','application/zip','application/x-zip-compressed'])
on conflict(id) do update set public=false,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;

create or replace function public.can_use_business_trust_file(p_name text,p_operation text)
returns boolean language plpgsql stable security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_business uuid; v_delivery boolean; v_linked boolean;
begin
  if auth.uid() is null or p_name is null or p_name !~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/(entregas/)?[A-Za-z0-9._-]+$' then return false; end if;
  v_business:=split_part(p_name,'/',1)::uuid;
  v_delivery:=split_part(p_name,'/',2)='entregas';
  if p_operation='INSERT' then
    if v_delivery then
      return public.has_platform_permission('trust.review') and exists(select 1 from public.business_trust_requests r
        where r.business_id=v_business and r.status in ('IN_PREPARATION','IN_REVIEW'));
    end if;
    return public.can_operate_business(v_business) and exists(select 1 from public.business_trust_requests r
      where r.business_id=v_business and r.status='DOCUMENTS_PENDING');
  end if;
  v_linked:=exists(select 1 from public.business_trust_documents d where d.storage_path=p_name);
  if p_operation='DELETE' then
    return not v_linked and case when v_delivery then public.has_platform_permission('trust.review') else public.can_operate_business(v_business) end;
  end if;
  if public.has_platform_permission('trust.review') then return v_linked or v_delivery; end if;
  return public.can_operate_business(v_business) and (not v_delivery or exists(select 1 from public.business_trust_documents d
    join public.business_trust_requests r on r.id=d.request_id where d.storage_path=p_name and r.status='DELIVERED'));
end;
$function$;
revoke all on function public.can_use_business_trust_file(text,text) from public,anon;
grant execute on function public.can_use_business_trust_file(text,text) to authenticated;
create policy business_trust_files_read on storage.objects for select to authenticated
  using(bucket_id='business-trust' and public.can_use_business_trust_file(name,'SELECT'));
create policy business_trust_files_insert on storage.objects for insert to authenticated
  with check(bucket_id='business-trust' and public.can_use_business_trust_file(name,'INSERT'));
create policy business_trust_files_delete on storage.objects for delete to authenticated
  using(bucket_id='business-trust' and public.can_use_business_trust_file(name,'DELETE'));
