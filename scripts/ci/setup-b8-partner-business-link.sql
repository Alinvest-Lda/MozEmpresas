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

create table public.platform_members(user_id uuid, role text, active boolean);
create table public.businesses(id uuid primary key, archived_at timestamptz);
create table public.partner_accounts(id uuid primary key, business_id uuid unique, updated_at timestamptz default now());
create table public.partner_relationship_audit(
  id bigint generated always as identity primary key,
  entity_type text,
  entity_id uuid,
  account_id uuid,
  actor_user_id uuid,
  action text,
  before_state jsonb,
  after_state jsonb,
  reason text,
  created_at timestamptz default now()
);

create or replace function public.test_capture_partner_account_audit()
returns trigger language plpgsql
as $$
begin
  insert into public.partner_relationship_audit(
    entity_type,entity_id,account_id,actor_user_id,action,before_state,after_state,reason
  ) values (
    'PARTNER_ACCOUNT',new.id,new.id,auth.uid(),'UPDATED',to_jsonb(old),to_jsonb(new),
    coalesce(nullif(current_setting('app.partner_change_reason',true),''),'Alteração administrativa registada')
  );
  return new;
end;
$$;
create trigger test_partner_account_audit
after update on public.partner_accounts
for each row execute function public.test_capture_partner_account_audit();

insert into public.platform_members values ('00000000-0000-4000-8000-000000000001','super_admin',true);
insert into public.businesses(id,archived_at) values ('11111111-1111-4111-8111-111111111111',null);
insert into public.partner_accounts(id,business_id) values ('22222222-2222-4222-8222-222222222222',null);
