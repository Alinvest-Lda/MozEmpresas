create schema if not exists auth;

do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role; end if;
end;
$roles$;

create or replace function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;

create table public.platform_members (
  user_id uuid not null,
  role text not null,
  active boolean not null default true
);
grant select on public.platform_members to authenticated;

create table public.partner_ad_products (
  id uuid primary key,
  credit_price integer
);

insert into public.partner_ad_products(id,credit_price)
values ('11111111-1111-4111-8111-111111111111', 25);
insert into public.platform_members(user_id,role,active)
values ('00000000-0000-4000-8000-000000000001','super_admin',true);
