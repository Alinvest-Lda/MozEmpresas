-- Audited management of what ALINVEST sells and publishes, plus company image uploads.

-- ---------------------------------------------------------------------------
-- 1. Commercial catalogue
-- ---------------------------------------------------------------------------
create table if not exists public.platform_catalogue_audit_log(
  id uuid primary key default gen_random_uuid(),
  kind text not null check(kind in ('SERVICE','CREDIT_PACKAGE','BUSINESS_AD','PARTNER_AD','PLAN','CATEGORY','REPOSITORY_ITEM','REVIEW')),
  item_id uuid not null,
  actor_user_id uuid references auth.users(id) on delete set null,
  action text not null check(action in ('CREATED','UPDATED','DELETED')),
  old_data jsonb,
  new_data jsonb,
  reason text not null check(length(btrim(reason)) between 8 and 500),
  created_at timestamptz not null default now()
);
create index if not exists platform_catalogue_audit_item_idx on public.platform_catalogue_audit_log(kind,item_id,created_at desc);
create index if not exists platform_catalogue_audit_actor_idx on public.platform_catalogue_audit_log(actor_user_id);
create index if not exists platform_catalogue_audit_created_idx on public.platform_catalogue_audit_log(created_at desc);
alter table public.platform_catalogue_audit_log enable row level security;
revoke all on public.platform_catalogue_audit_log from public,anon,authenticated;
grant select on public.platform_catalogue_audit_log to authenticated;
revoke update,delete,truncate on public.platform_catalogue_audit_log from service_role;
drop policy if exists "staff read catalogue audit" on public.platform_catalogue_audit_log;
create policy "staff read catalogue audit" on public.platform_catalogue_audit_log for select to authenticated
using (
  (select public.has_platform_permission('platform.audit.view'))
  or (kind in ('SERVICE','CREDIT_PACKAGE','BUSINESS_AD','PARTNER_AD','PLAN') and (select public.has_platform_permission('commercial.manage')))
  or (kind='CATEGORY' and (select public.has_platform_permission('businesses.manage')))
  or (kind in ('REPOSITORY_ITEM','REVIEW') and (select public.has_platform_permission('content.manage')))
);

-- Any active internal member (including read-only roles) could change prices directly.
-- Writes now exist only through admin_save_catalogue_item, which records who and why.
drop policy if exists "platform staff manage ad products" on public.ad_products;
drop policy if exists "platform admins manage partner ad products" on public.partner_ad_products;
revoke insert,update,delete,truncate on
  public.ad_products,public.partner_ad_products,public.credit_packages,
  public.platform_services,public.platform_plans,public.business_categories
from anon,authenticated;

drop policy if exists "commercial staff read ad products" on public.ad_products;
create policy "commercial staff read ad products" on public.ad_products for select to authenticated
using ((select public.has_platform_permission('commercial.manage')));
drop policy if exists "commercial staff read partner ad products" on public.partner_ad_products;
create policy "commercial staff read partner ad products" on public.partner_ad_products for select to authenticated
using ((select public.has_platform_permission('commercial.manage')));
drop policy if exists "commercial staff read credit packages" on public.credit_packages;
create policy "commercial staff read credit packages" on public.credit_packages for select to authenticated
using ((select public.has_platform_permission('commercial.manage')));
drop policy if exists "commercial staff read platform services" on public.platform_services;
create policy "commercial staff read platform services" on public.platform_services for select to authenticated
using ((select public.has_platform_permission('commercial.manage')));
drop policy if exists "commercial staff read platform plans" on public.platform_plans;
create policy "commercial staff read platform plans" on public.platform_plans for select to authenticated
using ((select public.has_platform_permission('commercial.manage')));

-- One entry point per item. Codes and slugs are fixed at creation because orders,
-- campaigns and public addresses refer to them; items are retired, never deleted.
create or replace function public.admin_save_catalogue_item(
  p_kind text,p_id uuid,p_data jsonb,p_reason text
) returns uuid
language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare
  v_actor uuid:=auth.uid();
  v_reason text:=btrim(coalesce(p_reason,''));
  v_name text:=btrim(coalesce(p_data->>'name',''));
  v_code text:=btrim(coalesce(p_data->>'code',''));
  v_description text:=nullif(btrim(coalesce(p_data->>'description','')),'');
  v_active boolean:=coalesce((p_data->>'active')::boolean,true);
  v_price numeric:=nullif(btrim(coalesce(p_data->>'price','')),'')::numeric;
  v_duration integer:=nullif(btrim(coalesce(p_data->>'duration_days','')),'')::integer;
  v_capacity integer:=nullif(btrim(coalesce(p_data->>'capacity','')),'')::integer;
  v_credits integer:=nullif(btrim(coalesce(p_data->>'credits','')),'')::integer;
  v_surface text:=nullif(btrim(coalesce(p_data->>'surface','')),'');
  v_slot text:=nullif(btrim(coalesce(p_data->>'slot','')),'');
  v_billing text:=nullif(btrim(coalesce(p_data->>'billing','')),'');
  v_category text:=nullif(btrim(coalesce(p_data->>'category','')),'');
  v_table regclass;
  v_old jsonb;
  v_new jsonb;
  v_id uuid:=p_id;
begin
  if v_actor is null or p_kind is null or not public.has_platform_permission(
    case when p_kind='CATEGORY' then 'businesses.manage' else 'commercial.manage' end
  ) then raise exception 'FORBIDDEN' using errcode='42501'; end if;

  v_table:=case p_kind
    when 'SERVICE' then 'public.platform_services'::regclass
    when 'CREDIT_PACKAGE' then 'public.credit_packages'::regclass
    when 'BUSINESS_AD' then 'public.ad_products'::regclass
    when 'PARTNER_AD' then 'public.partner_ad_products'::regclass
    when 'PLAN' then 'public.platform_plans'::regclass
    when 'CATEGORY' then 'public.business_categories'::regclass end;
  if v_table is null or p_data is null or length(v_reason) not between 8 and 500
    or length(v_name) not between 2 and 160 or length(coalesce(v_description,''))>4000 then
    raise exception 'INVALID_CATALOGUE_ITEM' using errcode='22023';
  end if;
  if p_id is null and v_code !~ '^[A-Za-z0-9]+([_-][A-Za-z0-9]+)*$' or length(v_code)>80 then
    raise exception 'INVALID_CATALOGUE_CODE' using errcode='22023';
  end if;
  if v_price is not null and (v_price<0 or v_price>=10000000000 or v_price<>round(v_price,2)) then
    raise exception 'INVALID_CATALOGUE_PRICE' using errcode='22023';
  end if;

  if p_id is not null then
    execute format('select to_jsonb(t) from %s t where t.id=$1 for update',v_table) into v_old using p_id;
    if v_old is null then raise exception 'CATALOGUE_ITEM_NOT_FOUND' using errcode='P0002'; end if;
  end if;

  if p_kind='SERVICE' then
    if v_description is null or v_category is null or v_billing is null
      or v_billing not in ('ONE_TIME','MONTHLY','ANNUAL','QUOTE') then
      raise exception 'INVALID_SERVICE' using errcode='22023';
    end if;
    if v_billing='QUOTE' then v_price:=null; v_duration:=null;
    elsif coalesce(v_price,0)<=0 or (v_duration is not null and v_duration not between 1 and 3660) then
      raise exception 'INVALID_CATALOGUE_PRICE' using errcode='22023';
    end if;
    if p_id is null then
      insert into public.platform_services(slug,name,description,category,price,currency,billing,active,default_term_days,renewal_period)
      values(lower(v_code),v_name,v_description,v_category,v_price,'MZN',v_billing,v_active,v_duration,
        case when v_billing in ('MONTHLY','ANNUAL') then v_billing end) returning id into v_id;
    else
      update public.platform_services set name=v_name,description=v_description,category=v_category,price=v_price,
        billing=v_billing,active=v_active,default_term_days=v_duration,
        renewal_period=case when v_billing in ('MONTHLY','ANNUAL') then v_billing end where id=p_id;
    end if;
  elsif p_kind='CREDIT_PACKAGE' then
    if coalesce(v_credits,0)<=0 or coalesce(v_price,0)<=0 then
      raise exception 'INVALID_CATALOGUE_PRICE' using errcode='22023';
    end if;
    if p_id is null then
      insert into public.credit_packages(code,name,credit_volume,price_mzn,active)
      values(upper(v_code),v_name,v_credits,v_price,v_active) returning id into v_id;
    else
      update public.credit_packages set name=v_name,credit_volume=v_credits,price_mzn=v_price,active=v_active where id=p_id;
    end if;
  elsif p_kind='BUSINESS_AD' then
    if coalesce(v_credits,0)<=0 or coalesce(v_price,0)<=0 or coalesce(v_duration,0) not between 1 and 365
      or coalesce(v_capacity,0) not between 1 and 1000 or v_surface is null or v_slot is null then
      raise exception 'INVALID_AD_PRODUCT' using errcode='22023';
    end if;
    if p_id is null then
      insert into public.ad_products(code,name,placement,slot,description,duration_days,direct_price_mzn,credit_price,capacity,active)
      values(upper(v_code),v_name,v_surface,v_slot,v_description,v_duration,v_price,v_credits,v_capacity,v_active) returning id into v_id;
    else
      -- The place an existing format occupies is what past buyers paid for.
      if (v_old->>'placement') is distinct from v_surface or (v_old->>'slot') is distinct from v_slot then
        raise exception 'AD_INVENTORY_IMMUTABLE' using errcode='23514';
      end if;
      update public.ad_products set name=v_name,description=v_description,duration_days=v_duration,direct_price_mzn=v_price,
        credit_price=v_credits,capacity=v_capacity,active=v_active,updated_at=now() where id=p_id;
    end if;
  elsif p_kind='PARTNER_AD' then
    if v_description is null or coalesce(v_price,0)<=0 or coalesce(v_duration,0) not between 1 and 365
      or coalesce(v_capacity,0) not between 1 and 1000 or v_surface is null or v_slot is null then
      raise exception 'INVALID_AD_PRODUCT' using errcode='22023';
    end if;
    if p_id is null then
      insert into public.partner_ad_products(code,name,description,placement,surface,slot,duration_days,price_mzn,capacity,active)
      values(upper(v_code),v_name,v_description,v_surface,v_surface,v_slot,v_duration,v_price,v_capacity,v_active) returning id into v_id;
    else
      if (v_old->>'surface') is distinct from v_surface or (v_old->>'slot') is distinct from v_slot then
        raise exception 'AD_INVENTORY_IMMUTABLE' using errcode='23514';
      end if;
      update public.partner_ad_products set name=v_name,description=v_description,duration_days=v_duration,
        price_mzn=v_price,capacity=v_capacity,active=v_active where id=p_id;
    end if;
  elsif p_kind='PLAN' then
    if v_price is null then raise exception 'INVALID_CATALOGUE_PRICE' using errcode='22023'; end if;
    if p_id is null then
      insert into public.platform_plans(code,name,description,monthly_price,currency,active)
      values(upper(v_code),v_name,v_description,v_price,'MZN',v_active) returning id into v_id;
    else
      update public.platform_plans set name=v_name,description=v_description,monthly_price=v_price,active=v_active,updated_at=now() where id=p_id;
    end if;
  else
    if p_id is null then
      insert into public.business_categories(name,slug) values(v_name,lower(v_code)) returning id into v_id;
    else
      update public.business_categories set name=v_name where id=p_id;
    end if;
  end if;

  execute format('select to_jsonb(t) from %s t where t.id=$1',v_table) into v_new using v_id;
  if v_old is not distinct from v_new or (v_old-'updated_at')=(v_new-'updated_at') then
    raise exception 'CATALOGUE_ITEM_UNCHANGED' using errcode='23514';
  end if;
  insert into public.platform_catalogue_audit_log(kind,item_id,actor_user_id,action,old_data,new_data,reason)
  values(p_kind,v_id,v_actor,case when p_id is null then 'CREATED' else 'UPDATED' end,v_old,v_new,v_reason);
  return v_id;
end;
$function$;
revoke all on function public.admin_save_catalogue_item(text,uuid,jsonb,text) from public,anon;
grant execute on function public.admin_save_catalogue_item(text,uuid,jsonb,text) to authenticated;

-- Offers are classified with the same categories the forms and the directory show, but the
-- foreign key still pointed at the unused listing_categories, refusing any chosen category.
alter table public.listings drop constraint if exists listings_category_id_fkey;
do $migrate_listing_categories$
begin
  if to_regclass('public.listing_categories') is not null then
    insert into public.business_categories(id,name,slug)
    select lc.id,lc.name,lc.slug from public.listing_categories lc
    where exists(select 1 from public.listings l where l.category_id=lc.id)
    on conflict do nothing;
    update public.listings l set category_id=bc.id
    from public.listing_categories lc
    join public.business_categories bc on bc.slug=lc.slug or bc.name=lc.name
    where l.category_id=lc.id and not exists(select 1 from public.business_categories x where x.id=l.category_id);
  end if;
end;
$migrate_listing_categories$;
alter table public.listings add constraint listings_category_id_fkey
  foreign key(category_id) references public.business_categories(id) on delete set null;

-- ---------------------------------------------------------------------------
-- 2. Repository (the public pages existed without tables or an editor)
-- ---------------------------------------------------------------------------
do $repository_type$
begin
  if to_regtype('public.repository_item_type') is null then
    create type public.repository_item_type as enum('DOCUMENT','GUIDE','TEMPLATE','REPORT','PUBLICATION','RESOURCE','OTHER');
  end if;
end;
$repository_type$;
create table if not exists public.repository_items(
  id uuid primary key default gen_random_uuid(),
  owner_id uuid references public.profiles(id) on delete set null,
  title text not null,
  slug text not null unique,
  description text,
  item_type public.repository_item_type not null,
  is_public boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.repository_files(
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.repository_items(id) on delete cascade,
  storage_path text not null,
  file_name text not null,
  mime_type text,
  size_bytes bigint,
  created_at timestamptz not null default now()
);
create index if not exists repository_items_public_created_idx on public.repository_items(is_public,created_at desc);
create index if not exists repository_items_owner_idx on public.repository_items(owner_id);
create index if not exists repository_files_item_idx on public.repository_files(item_id);
create unique index if not exists repository_files_storage_path_key on public.repository_files(storage_path);
alter table public.repository_items enable row level security;
alter table public.repository_files enable row level security;
revoke all on public.repository_items,public.repository_files from public,anon,authenticated;
grant select on public.repository_items,public.repository_files to anon,authenticated;
-- The original policies let any registered account publish as if it were MozEmpresas.
drop policy if exists "owners manage repository items" on public.repository_items;
drop policy if exists "repository owners manage files" on public.repository_files;
drop policy if exists "public repository readable" on public.repository_items;
create policy "public repository readable" on public.repository_items for select to anon,authenticated using(is_public);
drop policy if exists "content staff read repository" on public.repository_items;
create policy "content staff read repository" on public.repository_items for select to authenticated
using ((select public.has_platform_permission('content.manage')));
drop policy if exists "repository files readable" on public.repository_files;
create policy "repository files readable" on public.repository_files for select to anon,authenticated
using (exists(select 1 from public.repository_items r where r.id=item_id and r.is_public));
drop policy if exists "content staff read repository files" on public.repository_files;
create policy "content staff read repository files" on public.repository_files for select to authenticated
using ((select public.has_platform_permission('content.manage')));

create or replace function public.admin_save_repository_item(
  p_id uuid,p_title text,p_description text,p_item_type text,p_is_public boolean,p_reason text
) returns uuid
language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare
  v_actor uuid:=auth.uid(); v_old jsonb; v_new jsonb; v_id uuid; v_slug text;
  v_title text:=btrim(coalesce(p_title,'')); v_reason text:=btrim(coalesce(p_reason,''));
begin
  if v_actor is null or not public.has_platform_permission('content.manage') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  if length(v_title) not between 3 and 180 or length(coalesce(p_description,''))>8000 or p_is_public is null
    or p_item_type is null or p_item_type not in ('DOCUMENT','GUIDE','TEMPLATE','REPORT','PUBLICATION','RESOURCE','OTHER')
    or length(v_reason) not between 8 and 500 then
    raise exception 'INVALID_REPOSITORY_ITEM' using errcode='22023';
  end if;
  if p_id is null then
    v_slug:=btrim(left(regexp_replace(translate(lower(v_title),'áàâãäéèêëíìîïóòôõöúùûüçñ','aaaaaeeeeiiiiooooouuuucn'),'[^a-z0-9]+','-','g'),80),'-');
    v_slug:=coalesce(nullif(v_slug,''),'recurso')||'-'||left(replace(gen_random_uuid()::text,'-',''),6);
    insert into public.repository_items(owner_id,title,slug,description,item_type,is_public)
    values(v_actor,v_title,v_slug,nullif(btrim(coalesce(p_description,'')),''),p_item_type::public.repository_item_type,p_is_public)
    returning id into v_id;
  else
    select to_jsonb(r) into v_old from public.repository_items r where r.id=p_id for update;
    if v_old is null then raise exception 'REPOSITORY_ITEM_NOT_FOUND' using errcode='P0002'; end if;
    update public.repository_items set title=v_title,description=nullif(btrim(coalesce(p_description,'')),''),
      item_type=p_item_type::public.repository_item_type,is_public=p_is_public,updated_at=now() where id=p_id;
    v_id:=p_id;
  end if;
  select to_jsonb(r) into v_new from public.repository_items r where r.id=v_id;
  insert into public.platform_catalogue_audit_log(kind,item_id,actor_user_id,action,old_data,new_data,reason)
  values('REPOSITORY_ITEM',v_id,v_actor,case when p_id is null then 'CREATED' else 'UPDATED' end,v_old,v_new,v_reason);
  return v_id;
end;
$function$;
revoke all on function public.admin_save_repository_item(uuid,text,text,text,boolean,text) from public,anon;
grant execute on function public.admin_save_repository_item(uuid,text,text,text,boolean,text) to authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('repository-files','repository-files',false,20971520,array[
  'application/pdf','image/jpeg','image/png','image/webp','application/msword',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document','application/vnd.ms-excel',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','application/vnd.ms-powerpoint',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation'])
on conflict(id) do update set public=excluded.public,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;

-- Files are uploaded by the browser straight to Storage, then attached here. The function
-- takes type and size from Storage itself rather than from the caller.
create or replace function public.admin_attach_repository_file(p_item_id uuid,p_storage_path text,p_file_name text)
returns uuid
language plpgsql security definer set search_path=pg_catalog,public,auth,storage,pg_temp
as $function$
declare v_id uuid; v_metadata jsonb;
begin
  if auth.uid() is null or not public.has_platform_permission('content.manage') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  if p_item_id is null or length(btrim(coalesce(p_file_name,''))) not between 1 and 200
    or split_part(coalesce(p_storage_path,''),'/',1)<>p_item_id::text then
    raise exception 'INVALID_REPOSITORY_FILE' using errcode='22023';
  end if;
  if not exists(select 1 from public.repository_items where id=p_item_id) then
    raise exception 'REPOSITORY_ITEM_NOT_FOUND' using errcode='P0002';
  end if;
  select coalesce(o.metadata,'{}'::jsonb) into v_metadata from storage.objects o
  where o.bucket_id='repository-files' and o.name=p_storage_path;
  if not found then raise exception 'REPOSITORY_FILE_NOT_UPLOADED' using errcode='P0002'; end if;
  insert into public.repository_files(item_id,storage_path,file_name,mime_type,size_bytes)
  values(p_item_id,p_storage_path,btrim(p_file_name),v_metadata->>'mimetype',(v_metadata->>'size')::bigint)
  returning id into v_id;
  return v_id;
end;
$function$;
revoke all on function public.admin_attach_repository_file(uuid,text,text) from public,anon;
grant execute on function public.admin_attach_repository_file(uuid,text,text) to authenticated;

create or replace function public.admin_detach_repository_file(p_file_id uuid)
returns text
language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_path text;
begin
  if auth.uid() is null or not public.has_platform_permission('content.manage') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  delete from public.repository_files where id=p_file_id returning storage_path into v_path;
  if v_path is null then raise exception 'REPOSITORY_FILE_NOT_FOUND' using errcode='P0002'; end if;
  return v_path;
end;
$function$;
revoke all on function public.admin_detach_repository_file(uuid) from public,anon;
grant execute on function public.admin_detach_repository_file(uuid) to authenticated;

drop policy if exists "content staff manage repository storage" on storage.objects;
create policy "content staff manage repository storage" on storage.objects for all to authenticated
using (bucket_id='repository-files' and (select public.has_platform_permission('content.manage')))
with check (bucket_id='repository-files' and (select public.has_platform_permission('content.manage')));
-- Reading requires an account, as the page already announced.
drop policy if exists "members read public repository storage" on storage.objects;
create policy "members read public repository storage" on storage.objects for select to authenticated
using (bucket_id='repository-files' and exists(
  select 1 from public.repository_files f join public.repository_items r on r.id=f.item_id
  where f.storage_path=storage.objects.name and r.is_public));

-- ---------------------------------------------------------------------------
-- 3. Company reviews, only from buyers whose order the seller completed
-- ---------------------------------------------------------------------------
create table if not exists public.reviews(
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references public.profiles(id) on delete restrict,
  resource_type text not null,
  resource_id uuid not null,
  rating integer not null check(rating between 1 and 5),
  body text,
  created_at timestamptz not null default now()
);
alter table public.reviews
  add column if not exists order_id uuid references public.commerce_orders(id) on delete set null,
  add column if not exists hidden_at timestamptz,
  add column if not exists updated_at timestamptz not null default now();
create unique index if not exists reviews_author_resource_key on public.reviews(author_id,resource_type,resource_id);
create index if not exists reviews_resource_created_idx on public.reviews(resource_type,resource_id,created_at desc);
create index if not exists reviews_order_idx on public.reviews(order_id);
alter table public.reviews enable row level security;
revoke all on public.reviews from public,anon,authenticated;
-- The author's identity and order stay out of the public API.
grant select(id,resource_type,resource_id,rating,body,created_at,hidden_at) on public.reviews to anon,authenticated;
drop policy if exists "users create reviews" on public.reviews;
drop policy if exists "reviews readable" on public.reviews;
create policy "reviews readable" on public.reviews for select to anon,authenticated using(hidden_at is null);
drop policy if exists "content staff read reviews" on public.reviews;
create policy "content staff read reviews" on public.reviews for select to authenticated
using ((select public.has_platform_permission('content.manage')));

create or replace function public.submit_business_review(p_order_id uuid,p_business_id uuid,p_rating integer,p_body text default null)
returns uuid
language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_actor uuid:=auth.uid(); v_owner uuid; v_name text; v_id uuid; v_body text:=nullif(btrim(coalesce(p_body,'')),'');
begin
  if v_actor is null then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;
  if p_rating is null or p_rating not between 1 and 5 or length(coalesce(v_body,''))>2000 then
    raise exception 'INVALID_REVIEW' using errcode='22023';
  end if;
  select b.owner_id,b.name into v_owner,v_name from public.businesses b
  where b.id=p_business_id and b.archived_at is null;
  if not found then raise exception 'BUSINESS_NOT_FOUND' using errcode='P0002'; end if;
  if v_owner=v_actor or exists(select 1 from public.business_members bm where bm.business_id=p_business_id and bm.user_id=v_actor) then
    raise exception 'REVIEW_OWN_BUSINESS_FORBIDDEN' using errcode='42501';
  end if;
  -- The completion must have been recorded by someone other than the reviewer.
  if not exists(
    select 1 from public.commerce_orders o
    join public.commerce_order_items i on i.order_id=o.id and i.seller_business_id=p_business_id
    where o.id=p_order_id and o.buyer_user_id=v_actor and o.status='COMPLETED'
      and exists(select 1 from public.commerce_order_events e
        where e.order_id=o.id and e.to_status='COMPLETED' and e.actor_user_id is distinct from v_actor)
  ) then raise exception 'REVIEW_REQUIRES_COMPLETED_ORDER' using errcode='42501'; end if;

  insert into public.reviews(author_id,resource_type,resource_id,rating,body,order_id)
  values(v_actor,'BUSINESS',p_business_id,p_rating,v_body,p_order_id)
  on conflict(author_id,resource_type,resource_id) do update
    set rating=excluded.rating,body=excluded.body,order_id=excluded.order_id,updated_at=now()
  returning id into v_id;
  begin
    insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
    values(v_owner,'BUSINESS_REVIEW','Nova avaliação da sua empresa',
      'Um comprador avaliou "'||left(v_name,120)||'" com '||p_rating||' em 5.','BUSINESS',p_business_id);
  exception when others then
    perform public.record_notification_delivery_failure('reviews','submit_business_review','BUSINESS',p_business_id,SQLSTATE);
  end;
  return v_id;
end;
$function$;
revoke all on function public.submit_business_review(uuid,uuid,integer,text) from public,anon;
grant execute on function public.submit_business_review(uuid,uuid,integer,text) to authenticated;

create or replace function public.get_my_business_review(p_business_id uuid)
returns table(rating integer,body text)
language sql stable security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
  select r.rating,r.body from public.reviews r
  where r.author_id=auth.uid() and r.resource_type='BUSINESS' and r.resource_id=p_business_id;
$function$;
revoke all on function public.get_my_business_review(uuid) from public,anon;
grant execute on function public.get_my_business_review(uuid) to authenticated;

create or replace function public.admin_set_review_visibility(p_review_id uuid,p_hidden boolean,p_reason text)
returns void
language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_actor uuid:=auth.uid(); v_hidden_at timestamptz; v_reason text:=btrim(coalesce(p_reason,''));
begin
  if v_actor is null or not public.has_platform_permission('content.manage') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  if p_review_id is null or p_hidden is null or length(v_reason) not between 8 and 500 then
    raise exception 'INVALID_REVIEW_MODERATION' using errcode='22023';
  end if;
  select hidden_at into v_hidden_at from public.reviews where id=p_review_id for update;
  if not found then raise exception 'REVIEW_NOT_FOUND' using errcode='P0002'; end if;
  if (v_hidden_at is not null)=p_hidden then raise exception 'REVIEW_VISIBILITY_UNCHANGED' using errcode='23514'; end if;
  update public.reviews set hidden_at=case when p_hidden then now() end where id=p_review_id;
  insert into public.platform_catalogue_audit_log(kind,item_id,actor_user_id,action,old_data,new_data,reason)
  values('REVIEW',p_review_id,v_actor,'UPDATED',jsonb_build_object('hidden',not p_hidden),jsonb_build_object('hidden',p_hidden),v_reason);
end;
$function$;
revoke all on function public.admin_set_review_visibility(uuid,boolean,text) from public,anon;
grant execute on function public.admin_set_review_visibility(uuid,boolean,text) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Company images: public bucket, each account writes only inside its own folder
-- ---------------------------------------------------------------------------
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('business-media','business-media',true,5242880,array['image/jpeg','image/png','image/webp'])
on conflict(id) do update set public=excluded.public,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;
drop policy if exists "business media owner upload" on storage.objects;
create policy "business media owner upload" on storage.objects for insert to authenticated
with check (bucket_id='business-media' and (storage.foldername(name))[1]=(select auth.uid())::text);
drop policy if exists "business media owner read" on storage.objects;
create policy "business media owner read" on storage.objects for select to authenticated
using (bucket_id='business-media' and (storage.foldername(name))[1]=(select auth.uid())::text);
drop policy if exists "business media owner delete" on storage.objects;
create policy "business media owner delete" on storage.objects for delete to authenticated
using (bucket_id='business-media' and (storage.foldername(name))[1]=(select auth.uid())::text);
