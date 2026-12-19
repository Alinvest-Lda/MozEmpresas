create role authenticated;
create role anon;
create schema auth;
create function auth.uid() returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
create type public.opportunity_status as enum ('DRAFT','PUBLISHED','CLOSED','ARCHIVED');
create table public.opportunities(id uuid primary key,partner_account_id uuid not null,status public.opportunity_status not null,opens_at timestamptz,closes_at timestamptz,updated_at timestamptz not null default now());
create table public.opportunity_applications(id uuid primary key,opportunity_id uuid not null references public.opportunities(id),status text not null,updated_at timestamptz not null default now());
create function public.current_partner_account_id() returns uuid language sql stable
as $$ select nullif(current_setting('app.partner_account_id',true),'')::uuid $$;
create function public.current_partner_opportunity_role() returns text language sql stable
as $$ select nullif(current_setting('app.partner_role',true),'') $$;
