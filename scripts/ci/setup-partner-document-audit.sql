-- Isolated fixture for F3.71 partner document download audit.
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end
$roles$;

create schema if not exists auth;
create table auth.users(id uuid primary key, email text not null);
create table public.partner_accounts(id uuid primary key, name text not null);
create table public.partner_documents(id uuid primary key, account_id uuid not null references public.partner_accounts(id));

insert into auth.users values
 ('20000000-0000-4000-8000-000000000001','partner@example.test');
insert into public.partner_accounts values
 ('10000000-0000-4000-8000-000000000001','Parceiro de teste');
insert into public.partner_documents values
 ('30000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001');
