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
create table public.opportunities(
 id uuid primary key, partner_account_id uuid, owner_id uuid not null,
 status public.opportunity_status not null, opens_at timestamptz, closes_at timestamptz,
 updated_at timestamptz not null default now()
);
create table public.opportunity_applications(
 id uuid primary key, opportunity_id uuid not null references public.opportunities(id),
 applicant_user_id uuid not null, status text not null, updated_at timestamptz not null default now()
);
create or replace function public.current_partner_account_id() returns uuid language sql stable
as $$ select nullif(current_setting('app.partner_account_id',true),'')::uuid $$;
create or replace function public.current_partner_opportunity_role() returns text language sql stable
as $$ select nullif(current_setting('app.partner_role',true),'') $$;

alter table public.opportunities enable row level security;
alter table public.opportunity_applications enable row level security;
grant select,insert,update,delete on public.opportunities to authenticated;
grant select,insert,update,delete on public.opportunity_applications to authenticated;

create policy "opportunities readable by authenticated users and partner accou"
on public.opportunities for select to authenticated
using (status='PUBLISHED' or owner_id=(select auth.uid())
 or (partner_account_id=public.current_partner_account_id() and public.current_partner_opportunity_role() is not null));
create policy "partner account managers manage opportunities"
on public.opportunities for all to authenticated
using (partner_account_id=public.current_partner_account_id() and public.current_partner_opportunity_role() in ('owner','manager'))
with check (partner_account_id=public.current_partner_account_id() and public.current_partner_opportunity_role() in ('owner','manager'));
create policy "opportunity applications readable by applicant or partner accou"
on public.opportunity_applications for select to authenticated
using (applicant_user_id=(select auth.uid()) or exists(
 select 1 from public.opportunities o where o.id=opportunity_applications.opportunity_id
 and o.partner_account_id=public.current_partner_account_id()
 and public.current_partner_opportunity_role() in ('owner','manager','analyst','viewer')));
create policy "partner managers update opportunity applications"
on public.opportunity_applications for update to authenticated
using (exists(select 1 from public.opportunities o where o.id=opportunity_applications.opportunity_id
 and o.partner_account_id=public.current_partner_account_id()
 and public.current_partner_opportunity_role() in ('owner','manager')))
with check (exists(select 1 from public.opportunities o where o.id=opportunity_applications.opportunity_id
 and o.partner_account_id=public.current_partner_account_id()
 and public.current_partner_opportunity_role() in ('owner','manager')));
