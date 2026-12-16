\set ON_ERROR_STOP on
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;

drop table if exists public.access_audit_log cascade;
drop table if exists public.business_invitations cascade;
drop table if exists public.business_members cascade;
drop table if exists public.businesses cascade;

create schema if not exists auth;
create or replace function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid $$;
create or replace function auth.jwt() returns jsonb
language sql stable
as $$ select jsonb_build_object('email', nullif(current_setting('request.jwt.claim.email', true),'')) $$;

create table public.profiles (
  id uuid primary key,
  user_type text not null default 'empresa',
  account_status text
);
create or replace function public.is_partner_account() returns boolean
language sql stable
as $$ select coalesce(nullif(current_setting('request.jwt.claim.partner', true),''),'false')::boolean $$;

create table public.businesses (
  id uuid primary key,
  owner_id uuid not null,
  name text not null,
  archived_at timestamptz
);
create table public.business_members (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id),
  user_id uuid not null,
  role text not null default 'member',
  created_at timestamptz not null default now(),
  unique (business_id,user_id)
);
create table public.business_invitations (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id),
  email text not null,
  role text not null default 'member',
  invited_by uuid not null,
  token_hash text not null unique,
  expires_at timestamptz not null default (now() + interval '7 days'),
  accepted_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.access_audit_log (
  id uuid primary key default gen_random_uuid(),
  business_id uuid,
  actor_user_id uuid not null,
  target_user_id uuid,
  action text not null,
  role_from text,
  role_to text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create or replace function public.capture_test_invitation_audit()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public, auth, pg_temp
as $$
begin
  insert into public.access_audit_log(business_id,actor_user_id,action,role_to,metadata)
  values(new.business_id,auth.uid(),'INVITE_SENT',new.role,jsonb_build_object('email',lower(new.email)));
  return null;
end
$$;
create trigger capture_test_invitation_audit
after insert on public.business_invitations
for each row execute function public.capture_test_invitation_audit();

alter table public.business_invitations enable row level security;
alter table public.business_members enable row level security;
alter table public.businesses enable row level security;
alter table public.access_audit_log enable row level security;

grant usage on schema public,auth to authenticated;
grant execute on function public.is_partner_account() to authenticated;
grant select on public.profiles to authenticated;
grant execute on function auth.uid(),auth.jwt() to authenticated;
grant select,insert,update on public.business_invitations to authenticated;
grant select,insert on public.business_members to authenticated;
grant select on public.businesses to authenticated;
grant select,insert on public.access_audit_log to authenticated;

create policy business_invitations_admin_insert on public.business_invitations
for insert to authenticated with check (true);
create policy test_business_invitations_read on public.business_invitations
for select to authenticated using (true);
create policy business_invitations_invitee_accept on public.business_invitations
for update to authenticated using (true) with check (true);
create policy business_invitations_manage on public.business_invitations
for all to authenticated using (true) with check (true);
create policy members_insert_invitation on public.business_members
for insert to authenticated with check (true);
create policy test_business_members_read on public.business_members
for select to authenticated using (true);
create policy members_insert_self on public.business_members
for insert to authenticated with check (user_id=(select auth.uid()));
create policy access_audit_log_insert on public.access_audit_log
for insert to authenticated with check (actor_user_id=(select auth.uid()));

insert into public.profiles(id,user_type,account_status) values
 ('10000000-0000-4000-8000-000000000001','empresa','ACTIVE'),
 ('10000000-0000-4000-8000-000000000002','empresa','ACTIVE'),
 ('10000000-0000-4000-8000-000000000003','empresa','ACTIVE'),
 ('10000000-0000-4000-8000-000000000004','empresa','ACTIVE'),
 ('10000000-0000-4000-8000-000000000005','empresa','ACTIVE'),
 ('10000000-0000-4000-8000-000000000006','empresa','SUSPENDED'),
 ('10000000-0000-4000-8000-000000000007','parceiro','ACTIVE'),
 ('10000000-0000-4000-8000-000000000008','empresa','ACTIVE');

insert into public.businesses(id,owner_id,name,archived_at) values
 ('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','Empresa Activa',null),
 ('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000001','Empresa Arquivada',now());
insert into public.business_members(business_id,user_id,role) values
 ('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','owner'),
 ('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000004','admin');

-- Existing membership and edge-case invitation fixtures.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
insert into public.business_members(business_id,user_id,role)
values ('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000008','member');
insert into public.business_invitations(business_id,email,role,invited_by,token_hash,expires_at)
values
 ('20000000-0000-4000-8000-000000000002','archived@example.test','member','10000000-0000-4000-8000-000000000001',repeat('1',64),now()+interval '1 day'),
 ('20000000-0000-4000-8000-000000000001','expired@example.test','member','10000000-0000-4000-8000-000000000001',repeat('2',64),now()-interval '1 day'),
 ('20000000-0000-4000-8000-000000000001','duplicate@example.test','member','10000000-0000-4000-8000-000000000001',repeat('3',64),now()+interval '1 day');
