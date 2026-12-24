-- Isolated fixture for platform staff governance migrations F3.56/F3.57.
do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;
create schema if not exists auth;
grant usage on schema auth to authenticated;
create table auth.users(id uuid primary key,email text not null);
create table auth.sessions(id uuid primary key,user_id uuid not null references auth.users(id));
create table public.profiles(id uuid primary key references auth.users(id),full_name text,account_status text not null);
create table public.platform_members(user_id uuid primary key references auth.users(id),role text not null,active boolean not null);
grant select on public.platform_members to authenticated;
create or replace function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
insert into auth.users values
 ('40000000-0000-4000-8000-000000000001','actor@example.test'),
 ('40000000-0000-4000-8000-000000000002','staff@example.test'),
 ('40000000-0000-4000-8000-000000000003','admin@example.test'),
 ('40000000-0000-4000-8000-000000000004','ordinary@example.test');
insert into public.profiles values
 ('40000000-0000-4000-8000-000000000001','Actor Admin','ACTIVE'),
 ('40000000-0000-4000-8000-000000000002','Staff Member','ACTIVE'),
 ('40000000-0000-4000-8000-000000000003','Second Admin','ACTIVE'),
 ('40000000-0000-4000-8000-000000000004','Ordinary User','ACTIVE');
insert into public.platform_members values
 ('40000000-0000-4000-8000-000000000001','super_admin',true),
 ('40000000-0000-4000-8000-000000000002','support',true),
 ('40000000-0000-4000-8000-000000000003','super_admin',true);
insert into auth.sessions values
 ('50000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000002');
