\set ON_ERROR_STOP on
do $$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $$;
create table public.opportunities (
  id uuid primary key,
  owner_id uuid not null,
  partner_account_id uuid,
  created_at timestamptz not null default now(),
  title text not null,
  status text not null
);
grant select,insert,update,delete on public.opportunities to authenticated;
insert into public.opportunities(id,owner_id,partner_account_id,title,status)
values ('30000000-0000-4000-8000-000000000001',
        '00000000-0000-4000-8000-000000000001',
        '40000000-0000-4000-8000-000000000001',
        'Oportunidade original','PUBLISHED');
