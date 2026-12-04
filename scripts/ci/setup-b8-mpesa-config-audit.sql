create schema if not exists private;

do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role; end if;
end;
$roles$;

create schema if not exists auth;
create or replace function auth.uid()
returns uuid language sql stable
as $function$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $function$;
create table public.platform_members(user_id uuid,role text,active boolean);
insert into public.platform_members values
  ('00000000-0000-4000-8000-000000000001','super_admin',true),
  ('00000000-0000-4000-8000-000000000002','super_admin',true);

drop table if exists private.mpesa_gateway_config cascade;
create table private.mpesa_gateway_config (
  singleton boolean primary key default true,
  environment text not null,
  api_base_url text not null,
  c2b_port integer not null,
  status_port integer not null,
  c2b_path text not null,
  status_path text not null,
  origin text not null,
  service_provider_code text not null,
  response_url text,
  timeout_ms integer not null,
  sandbox_test_enabled boolean not null,
  sandbox_test_msisdn text,
  sandbox_test_amount numeric(12,2) not null,
  api_key_secret_id uuid,
  public_key_secret_id uuid,
  configured boolean not null,
  updated_by uuid,
  updated_at timestamptz not null default now()
);
