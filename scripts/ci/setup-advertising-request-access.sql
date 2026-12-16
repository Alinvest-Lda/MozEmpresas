do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role; end if;
end;
$$;

create table public.advertising_requests (
  id uuid primary key default gen_random_uuid(),
  status text not null
);
alter table public.advertising_requests enable row level security;
grant select on public.advertising_requests to anon, authenticated, service_role;
