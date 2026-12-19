create schema if not exists auth;
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
end
$roles$;
create or replace function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
create type public.opportunity_status as enum ('DRAFT','PUBLISHED','CLOSED','ARCHIVED');
create table public.opportunities (
  id uuid primary key,
  owner_id uuid not null,
  partner_account_id uuid,
  status public.opportunity_status not null,
  opens_at timestamptz,
  closes_at timestamptz,
  updated_at timestamptz not null default now()
);
insert into public.opportunities(id,owner_id,status) values
 ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','DRAFT'),
 ('10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000002','DRAFT'),
 ('10000000-0000-4000-8000-000000000003','20000000-0000-4000-8000-000000000001','DRAFT')
;
update public.opportunities set partner_account_id='30000000-0000-4000-8000-000000000001'
where id='10000000-0000-4000-8000-000000000003';
grant usage on schema public, auth to authenticated;
grant execute on function auth.uid() to authenticated;
