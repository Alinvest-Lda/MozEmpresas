\set ON_ERROR_STOP on
do $roles$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $roles$;
alter role service_role bypassrls;
create table public.advertising_requests (
  id uuid primary key default gen_random_uuid(),
  company_name text not null,
  contact_name text not null,
  email text not null,
  status text not null default 'REQUESTED',
  created_at timestamptz not null default now()
);
alter table public.advertising_requests enable row level security;
grant insert on public.advertising_requests to anon,authenticated,service_role;
create policy "public can request advertising" on public.advertising_requests
for insert to anon,authenticated with check (true);
