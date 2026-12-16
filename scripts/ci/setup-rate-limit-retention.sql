do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'postgres') then
    create role postgres superuser;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role;
  end if;
end;
$$;

create table if not exists public.public_rate_limits (
  key_hash text primary key,
  window_started_at timestamptz not null,
  request_count integer not null,
  updated_at timestamptz not null default now()
);
