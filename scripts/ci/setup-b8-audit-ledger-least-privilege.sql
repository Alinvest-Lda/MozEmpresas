\set ON_ERROR_STOP on
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;
create schema if not exists auth;
create or replace function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;

create table public.access_audit_log(
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null,
  actor_user_id uuid not null,
  action text not null
);
create table public.audit_logs(
  id uuid primary key default gen_random_uuid(),
  actor_id uuid not null,
  action text not null
);
create table public.partner_relationship_audit(
  id uuid primary key default gen_random_uuid(),
  actor_user_id uuid,
  action text not null
);
alter table public.access_audit_log enable row level security;
alter table public.audit_logs enable row level security;
alter table public.partner_relationship_audit enable row level security;
grant all on public.access_audit_log,public.audit_logs,public.partner_relationship_audit to anon,authenticated;

create policy access_audit_log_insert on public.access_audit_log
  for insert to authenticated with check(actor_user_id=(select auth.uid()));
create policy access_audit_log_read on public.access_audit_log
  for select to authenticated using(actor_user_id=(select auth.uid()));
create policy audit_logs_read_own on public.audit_logs
  for select to authenticated using(actor_id=(select auth.uid()));
create policy partner_relationship_audit_admin_read on public.partner_relationship_audit
  for select to authenticated using(true);

insert into public.access_audit_log(business_id,actor_user_id,action)
values('50000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000001','EXISTING');
