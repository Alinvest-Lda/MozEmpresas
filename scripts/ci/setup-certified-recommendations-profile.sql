-- Isolated PostgreSQL fixture for certified recommendations/profile migration.
do $$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end $$;
create schema if not exists auth;
create schema if not exists storage;
create or replace function auth.uid() returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
create or replace function auth.jwt() returns jsonb language sql stable
as $$ select jsonb_build_object('email',coalesce(current_setting('request.jwt.claim.email',true),'')) $$;
create table auth.users(id uuid primary key);
create table public.businesses(
  id uuid primary key, owner_id uuid not null, is_public boolean not null default true,
  archived_at timestamptz, name text not null, slug text not null, description text, location text,
  phone text, email text, website text, logo_url text, cover_url text, category_id uuid
);
create table public.business_categories(id uuid primary key,name text not null);
create table public.business_members(
  business_id uuid not null references public.businesses(id), user_id uuid not null,
  role text not null, primary key(business_id,user_id)
);
create table public.business_special_tags(
  business_id uuid not null references public.businesses(id), tag_key text not null, status text not null
);
create table storage.buckets(
  id text primary key, name text not null, public boolean not null default false,
  allowed_mime_types text[]
);
create table storage.objects(
  id uuid primary key default gen_random_uuid(), bucket_id text not null references storage.buckets(id),
  name text not null
);
alter table storage.objects enable row level security;
alter table public.business_special_tags enable row level security;
insert into auth.users values
 ('10000000-0000-4000-8000-000000000001'),
 ('10000000-0000-4000-8000-000000000002');
insert into public.businesses(id,owner_id,name,slug,description,location) values
 ('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','Empresa Certificada','empresa-certificada','Descrição pública da empresa.','Maputo'),
 ('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','Empresa Recomendante','empresa-recomendante','Empresa cliente.','Maputo'),
 ('20000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000002','Outra Empresa Recomendante','outra-empresa','Outra empresa cliente.','Matola');
insert into public.business_special_tags values
 ('20000000-0000-4000-8000-000000000001','certified','active');
grant usage on schema public,auth,storage to anon,authenticated;
grant select on public.businesses,public.business_categories,public.business_members,public.business_special_tags to authenticated;
grant select,insert,update,delete on storage.objects to anon,authenticated;
grant select,insert,update,delete on storage.buckets to anon,authenticated;
