\set ON_ERROR_STOP on
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end
$roles$;

create table public.business_categories(id uuid primary key default gen_random_uuid(),name text);
create table public.listing_categories(id uuid primary key default gen_random_uuid(),name text);
create table public.platform_services(id uuid primary key default gen_random_uuid(),name text,active boolean default true);
create table public.businesses(id uuid primary key default gen_random_uuid(),name text);
create table public.listings(id uuid primary key default gen_random_uuid(),title text);
create table public.listing_media(id uuid primary key default gen_random_uuid(),listing_id uuid);
create table public.advertising_requests(id uuid primary key default gen_random_uuid(),company_name text);

alter table public.business_categories enable row level security;
alter table public.listing_categories enable row level security;
alter table public.platform_services enable row level security;
alter table public.businesses enable row level security;
alter table public.listings enable row level security;
alter table public.listing_media enable row level security;
alter table public.advertising_requests enable row level security;

grant all on public.business_categories,public.listing_categories,public.platform_services,
  public.businesses,public.listings,public.listing_media,public.advertising_requests
  to anon,authenticated,service_role;

create policy business_categories_public_read on public.business_categories for select to anon,authenticated using(true);
create policy listing_categories_public_read on public.listing_categories for select to anon,authenticated using(true);
create policy platform_services_public_read on public.platform_services for select to anon,authenticated using(active=true);
create policy businesses_public_read on public.businesses for select to anon,authenticated using(true);
create policy listings_public_read on public.listings for select to anon,authenticated using(true);
create policy listing_media_public_read on public.listing_media for select to anon,authenticated using(true);

create policy business_categories_authenticated_manage on public.business_categories for all to authenticated using(true) with check(true);
create policy listing_categories_authenticated_manage on public.listing_categories for all to authenticated using(true) with check(true);
create policy platform_services_authenticated_manage on public.platform_services for all to authenticated using(true) with check(true);
create policy businesses_authenticated_manage on public.businesses for all to authenticated using(true) with check(true);
create policy listings_authenticated_manage on public.listings for all to authenticated using(true) with check(true);
create policy listing_media_authenticated_manage on public.listing_media for all to authenticated using(true) with check(true);
create policy advertising_requests_public_insert on public.advertising_requests for insert to anon,authenticated with check(true);

insert into public.business_categories(name) values('Categoria');
insert into public.listing_categories(name) values('Categoria');
insert into public.platform_services(name,active) values('Serviço',true);
insert into public.businesses(name) values('Empresa');
insert into public.listings(title) values('Anúncio');
insert into public.listing_media(listing_id) values(gen_random_uuid());
