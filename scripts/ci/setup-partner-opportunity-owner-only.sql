do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
end;
$roles$;
create schema if not exists auth;
create or replace function auth.uid() returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
create type public.opportunity_status as enum ('DRAFT','PUBLISHED','CLOSED','ARCHIVED');
create table public.opportunities(id uuid primary key,partner_account_id uuid not null,status public.opportunity_status not null,opens_at timestamptz,closes_at timestamptz,updated_at timestamptz not null default now());
create table public.opportunity_applications(id uuid primary key,opportunity_id uuid not null references public.opportunities(id),status text not null,updated_at timestamptz not null default now());
create or replace function public.current_partner_account_id() returns uuid language sql stable
as $$ select nullif(current_setting('app.partner_account_id',true),'')::uuid $$;
create or replace function public.current_partner_opportunity_role() returns text language sql stable
as $$ select nullif(current_setting('app.partner_role',true),'') $$;
