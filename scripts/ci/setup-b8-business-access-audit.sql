do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
  if not exists(select 1 from pg_roles where rolname='postgres') then create role postgres superuser; end if;
end;
$roles$;
create schema if not exists auth;
create or replace function auth.uid() returns uuid language sql stable as
$$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;

create table public.platform_members(user_id uuid primary key,active boolean not null,role text not null);
create table public.businesses(id uuid primary key,owner_id uuid not null);
create table public.business_members(id uuid primary key default gen_random_uuid(),business_id uuid not null,user_id uuid not null,role text not null,unique(business_id,user_id));
create table public.listings(id uuid primary key,owner_id uuid not null,business_id uuid);
create table public.business_invitations(id uuid primary key default gen_random_uuid(),business_id uuid not null,email text not null,role text not null,invited_by uuid not null,token_hash text not null,expires_at timestamptz not null default now()+interval '7 days',accepted_at timestamptz,created_at timestamptz not null default now());
create table public.access_audit_log(id uuid primary key default gen_random_uuid(),business_id uuid,actor_user_id uuid not null,target_user_id uuid,action text not null,role_from text,role_to text,metadata jsonb not null default '{}'::jsonb,created_at timestamptz not null default now());

insert into public.businesses values
('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001'),
('10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000004');
insert into public.listings values('30000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000005','10000000-0000-4000-8000-000000000001');
insert into public.platform_members values('20000000-0000-4000-8000-000000000003',true,'super_admin');
insert into public.business_members(business_id,user_id,role) values
('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','owner'),
('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002','admin'),
('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000005','member');

create or replace function public.test_owner_transfer_b8()
returns void language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $function$
begin
  update public.businesses set owner_id='20000000-0000-4000-8000-000000000003' where id='10000000-0000-4000-8000-000000000001';
  delete from public.business_members where business_id='10000000-0000-4000-8000-000000000001' and user_id='20000000-0000-4000-8000-000000000001' and role='owner';
  insert into public.business_members(business_id,user_id,role)
  values('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000003','owner');
end;
$function$;
alter function public.test_owner_transfer_b8() owner to postgres;

-- The fixture grants the same table access expected by the authenticated PostgREST role.
grant select on public.platform_members,public.businesses,public.business_members,public.business_invitations,public.listings to authenticated;
grant update on public.businesses,public.listings to authenticated;
grant insert,update,delete on public.business_members to authenticated;
grant insert on public.business_invitations to authenticated;
grant execute on function public.test_owner_transfer_b8() to authenticated;

grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;
