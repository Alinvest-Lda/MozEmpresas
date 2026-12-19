\set ON_ERROR_STOP on
do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
end
$roles$;

create schema if not exists auth;
create schema if not exists private;
create schema if not exists storage;

create or replace function auth.uid() returns uuid
language sql stable
as $uid$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $uid$;

create or replace function storage.foldername(p_name text) returns text[]
language sql immutable
as $folder$ select (string_to_array(p_name,'/'))[1:array_length(string_to_array(p_name,'/'),1)-1] $folder$;

create table public.businesses(
  id uuid primary key,
  owner_id uuid not null,
  archived_at timestamptz,
  is_public boolean not null default true
);
create table public.business_members(
  business_id uuid not null references public.businesses(id),
  user_id uuid not null,
  role text not null,
  primary key(business_id,user_id)
);
create table public.platform_members(
  user_id uuid primary key,
  active boolean not null,
  role text not null
);
create table public.listings(
  id uuid primary key,
  owner_id uuid not null,
  business_id uuid references public.businesses(id),
  status text not null
);
create table public.listing_attachments(
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.listings(id),
  storage_path text not null,
  file_name text not null,
  mime_type text not null,
  size_bytes bigint not null default 0,
  kind text not null
);
create table public.listing_media(
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.listings(id),
  storage_path text not null,
  sort_order integer not null default 0
);
create table public.business_buyer_interests(
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id),
  listing_type text,
  created_at timestamptz not null default now()
);
create table public.business_partner_relationships(
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id),
  partner_business_id uuid not null references public.businesses(id),
  status text not null default 'ACTIVE',
  relationship_type text not null default 'PARTNERSHIP',
  notes text,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table public.business_promotions(
  id uuid primary key,
  business_id uuid not null references public.businesses(id),
  status text not null default 'PENDING'
);
create table public.business_promotion_targets(
  id uuid primary key default gen_random_uuid(),
  promotion_id uuid not null references public.business_promotions(id),
  target_type text not null,
  target_value text not null,
  created_at timestamptz not null default now()
);
create table public.service_requests(
  id uuid primary key default gen_random_uuid(),
  service_id uuid not null,
  requester_user_id uuid not null,
  requester_business_id uuid references public.businesses(id),
  status text not null default 'REQUESTED',
  currency text not null default 'MZN',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table storage.objects(
  id uuid primary key default gen_random_uuid(),
  bucket_id text not null,
  name text not null
);

create or replace function public.is_super_admin() returns boolean
language sql stable
as $super_admin$ select exists(
  select 1 from public.platform_members pm
  where pm.user_id=(select auth.uid()) and pm.active=true and pm.role='super_admin'
) $super_admin$;

create or replace function private.user_managed_business_ids()
returns setof uuid language sql stable security definer set search_path=''
as $managed$
  select b.id from public.businesses b
  where b.owner_id=(select auth.uid()) and b.archived_at is null
  union
  select bm.business_id from public.business_members bm
  join public.businesses b on b.id=bm.business_id
  where bm.user_id=(select auth.uid())
    and bm.role in ('owner','admin','operator')
    and b.archived_at is null
$managed$;

grant usage on schema public,auth,private,storage to authenticated;
grant usage on schema public,auth,storage to anon;
grant execute on function auth.uid(),private.user_managed_business_ids(),public.is_super_admin() to authenticated;
grant execute on function auth.uid(),storage.foldername(text) to anon,authenticated;
grant select,insert,delete on public.listing_attachments to authenticated;
grant select,insert,update,delete on public.listing_media to authenticated;
grant select,insert,delete on public.business_buyer_interests to authenticated;
grant select,insert,update,delete on public.business_partner_relationships to authenticated;
grant select,insert,update,delete on public.business_promotions,public.business_promotion_targets to authenticated;
grant select,insert on public.service_requests to authenticated;
grant select on public.listing_attachments,public.listing_media,storage.objects to anon,authenticated;
grant select on public.business_buyer_interests,public.business_partner_relationships,public.business_promotion_targets,public.service_requests to authenticated;
grant select on public.businesses,public.business_members,public.platform_members to authenticated,anon;
grant select on public.listings to authenticated,anon;

alter table public.listing_attachments enable row level security;
alter table public.listing_media enable row level security;
alter table public.business_buyer_interests enable row level security;
alter table public.business_partner_relationships enable row level security;
alter table public.business_promotion_targets enable row level security;
alter table public.service_requests enable row level security;
alter table storage.objects enable row level security;

create policy "business managers add listing attachments" on public.listing_attachments
for insert to authenticated with check (
  exists(select 1 from public.listings l where l.id=listing_attachments.listing_id and (
    exists(select 1 from public.business_members bm where bm.business_id=l.business_id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))
    or l.owner_id=(select auth.uid())
  ))
);
create policy "business managers delete listing attachments" on public.listing_attachments
for delete to authenticated using (
  exists(select 1 from public.listings l where l.id=listing_attachments.listing_id and (
    exists(select 1 from public.business_members bm where bm.business_id=l.business_id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))
    or l.owner_id=(select auth.uid())
  ))
);
create policy "listing attachments owner manager private read" on public.listing_attachments
for select to authenticated using (
  exists(select 1 from public.listings l where l.id=listing_attachments.listing_id and (
    l.owner_id=(select auth.uid())
    or exists(select 1 from public.business_members bm where bm.business_id=l.business_id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))
  ))
);
create policy "listing attachments published public read" on public.listing_attachments
for select to anon,authenticated using (
  exists(select 1 from public.listings l where l.id=listing_attachments.listing_id and l.status='PUBLISHED')
);
create policy "listing attachments active super admins read" on public.listing_attachments
for select to authenticated using ((select public.is_super_admin()));

create policy "listing media managers" on public.listing_media
for all to authenticated using (
  exists(select 1 from public.listings l where l.id=listing_media.listing_id and (
    l.owner_id=(select auth.uid())
    or exists(select 1 from public.business_members bm where bm.business_id=l.business_id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))
  ))
) with check (
  exists(select 1 from public.listings l where l.id=listing_media.listing_id and (
    l.owner_id=(select auth.uid())
    or exists(select 1 from public.business_members bm where bm.business_id=l.business_id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))
  ))
);
create policy "listing media readable" on public.listing_media
for select to anon,authenticated using (
  exists(select 1 from public.listings l where l.id=listing_media.listing_id and (
    l.status='PUBLISHED' or l.owner_id=(select auth.uid())
    or exists(select 1 from public.business_members bm where bm.business_id=l.business_id and bm.user_id=(select auth.uid()))
  ))
);

create policy "buyer interests managers delete" on public.business_buyer_interests
for delete to authenticated using (
  exists(select 1 from public.businesses b where b.id=business_buyer_interests.business_id and (
    b.owner_id=(select auth.uid())
    or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))
  ))
);
create policy "buyer interests managers insert" on public.business_buyer_interests
for insert to authenticated with check (
  exists(select 1 from public.businesses b where b.id=business_buyer_interests.business_id and (
    b.owner_id=(select auth.uid())
    or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))
  ))
);
create policy "buyer interests managers read" on public.business_buyer_interests
for select to authenticated using (
  exists(select 1 from public.businesses b where b.id=business_buyer_interests.business_id and (
    b.owner_id=(select auth.uid())
    or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))
  ))
);

create policy "partner relationships managers write" on public.business_partner_relationships
for all to authenticated using (
  exists(select 1 from public.businesses b where b.id=business_partner_relationships.business_id and (
    b.owner_id=(select auth.uid())
    or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid()) and bm.role in ('admin','operator'))
  ))
) with check (
  exists(select 1 from public.businesses b where b.id=business_partner_relationships.business_id and (
    b.owner_id=(select auth.uid())
    or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid()) and bm.role in ('admin','operator'))
  ))
);
create policy "partner relationships members read" on public.business_partner_relationships
for select to authenticated using (
  exists(select 1 from public.businesses b where b.id=business_partner_relationships.business_id and (
    b.owner_id=(select auth.uid()) or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid()))
  ))
  or exists(select 1 from public.businesses b where b.id=business_partner_relationships.partner_business_id and (
    b.owner_id=(select auth.uid()) or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid()))
  ))
);

create policy "business managers create promotion targets" on public.business_promotion_targets
for insert to authenticated with check (
  exists(select 1 from public.business_promotions bp where bp.id=business_promotion_targets.promotion_id and (
    exists(select 1 from public.businesses b where b.id=bp.business_id and b.owner_id=(select auth.uid()))
    or exists(select 1 from public.business_members bm where bm.business_id=bp.business_id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))
  ))
);
create policy "business managers read promotion targets" on public.business_promotion_targets
for select to authenticated using (
  exists(select 1 from public.business_promotions bp where bp.id=business_promotion_targets.promotion_id and (
    exists(select 1 from public.businesses b where b.id=bp.business_id and b.owner_id=(select auth.uid()))
    or exists(select 1 from public.business_members bm where bm.business_id=bp.business_id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))
  ))
);

create policy "service requests requester create" on public.service_requests
for insert to authenticated with check (
  requester_user_id=(select auth.uid()) and (
    requester_business_id is null
    or exists(select 1 from public.businesses b where b.id=service_requests.requester_business_id and b.owner_id=(select auth.uid()))
    or exists(select 1 from public.business_members bm where bm.business_id=service_requests.requester_business_id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))
  )
);
create policy "service requests requester read" on public.service_requests
for select to authenticated using (
  requester_user_id=(select auth.uid())
  or exists(select 1 from public.businesses b where b.id=service_requests.requester_business_id and b.owner_id=(select auth.uid()))
  or exists(select 1 from public.business_members bm where bm.business_id=service_requests.requester_business_id and bm.user_id=(select auth.uid()))
);

create policy "published listing attachments storage read" on storage.objects
for select to anon,authenticated using (
  bucket_id='listing-media' and (
    (storage.foldername(name))[1]=(select auth.uid())::text
    or exists(
      select 1 from public.listing_attachments la join public.listings l on l.id=la.listing_id
      where la.storage_path=objects.name and (
        l.status='PUBLISHED' or l.owner_id=(select auth.uid())
        or exists(select 1 from public.business_members bm where bm.business_id=l.business_id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))
        or (select public.is_super_admin())
      )
    )
  )
);
create policy "published opportunity attachments storage read" on storage.objects
for select to anon,authenticated using (bucket_id='publication-media');

insert into public.businesses(id,owner_id,archived_at,is_public) values
('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001',null,true),
('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002',now(),true),
('20000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000005',null,true);

insert into public.business_members(business_id,user_id,role) values
('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','owner'),
('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','owner'),
('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000004','admin'),
('20000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000005','owner');

insert into public.platform_members(user_id,active,role)
values('10000000-0000-4000-8000-000000000003',true,'super_admin');

insert into public.listings(id,owner_id,business_id,status) values
('30000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','PUBLISHED'),
('30000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000002','PUBLISHED');

insert into public.listing_attachments(id,listing_id,storage_path,file_name,mime_type,kind) values
('40000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','business/active/file.pdf','active.pdf','application/pdf','DOCUMENT'),
('40000000-0000-4000-8000-000000000002','30000000-0000-4000-8000-000000000002','business/archived/file.pdf','archived.pdf','application/pdf','DOCUMENT');

insert into public.listing_media(id,listing_id,storage_path) values
('50000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','business/active/image.jpg'),
('50000000-0000-4000-8000-000000000002','30000000-0000-4000-8000-000000000002','business/archived/image.jpg');

insert into public.business_buyer_interests(id,business_id,listing_type) values
('60000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002','PRODUCT');

insert into public.business_partner_relationships(id,business_id,partner_business_id) values
('70000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002');

insert into public.business_promotions(id,business_id,status) values
('80000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002','ACTIVE');

insert into public.business_promotion_targets(id,promotion_id,target_type,target_value) values
('90000000-0000-4000-8000-000000000001','80000000-0000-4000-8000-000000000001','LOCATION','MAPUTO');

insert into public.service_requests(id,service_id,requester_user_id,requester_business_id) values
('a0000000-0000-4000-8000-000000000001','b0000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000002');

insert into storage.objects(bucket_id,name) values
('listing-media','business/active/file.pdf'),
('listing-media','business/archived/file.pdf'),
('listing-media','10000000-0000-4000-8000-000000000002/pending-upload.pdf');
