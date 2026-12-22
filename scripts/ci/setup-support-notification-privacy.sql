-- Disposable PostgreSQL fixture for support-message notification privacy.
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end;
$roles$;

create schema if not exists auth;
create or replace function auth.uid()
returns uuid language sql stable
as $function$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $function$;

create table auth.users(id uuid primary key);
create table public.platform_members(user_id uuid primary key references auth.users(id),active boolean not null,role text not null);
create table public.support_tickets(
 id uuid primary key,
 user_id uuid not null references auth.users(id),
 assigned_to uuid references auth.users(id),
 subject text not null
);
create table public.support_messages(
 id uuid primary key default gen_random_uuid(),
 ticket_id uuid not null references public.support_tickets(id),
 sender_user_id uuid not null references auth.users(id),
 sender_role text not null check(sender_role in ('USER','BACKOFFICE')),
 body text not null,
 created_at timestamptz not null default now()
);
create table public.notifications(
 id bigint generated always as identity primary key,
 user_id uuid not null references auth.users(id),
 type text not null,
 title text not null,
 body text not null,
 resource_type text not null,
 resource_id uuid not null
);
create table public.notification_delivery_failures(
 id bigint generated always as identity primary key,
 source text not null,
 routine text not null,
 resource_type text not null,
 resource_id uuid not null,
 sqlstate text not null,
 created_at timestamptz not null default now()
);
create or replace function public.record_notification_delivery_failure(
 p_source text,p_routine text,p_resource_type text,p_resource_id uuid,p_sqlstate text
) returns void language sql security definer set search_path=pg_catalog,public,pg_temp
as $function$
 insert into public.notification_delivery_failures(source,routine,resource_type,resource_id,sqlstate)
 values(p_source,p_routine,p_resource_type,p_resource_id,p_sqlstate)
$function$;

insert into auth.users(id) values
 ('a1000000-0000-4000-8000-000000000001'),
 ('a1000000-0000-4000-8000-000000000002'),
 ('a1000000-0000-4000-8000-000000000003');
insert into public.platform_members(user_id,active,role) values
 ('a1000000-0000-4000-8000-000000000002',true,'super_admin'),
 ('a1000000-0000-4000-8000-000000000003',true,'super_admin');
insert into public.support_tickets(id,user_id,assigned_to,subject) values
 ('b1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000002','Pedido atribuído'),
 ('b1000000-0000-4000-8000-000000000002','a1000000-0000-4000-8000-000000000001',null,'Pedido sem atribuição');

create or replace function public.fail_support_notification_for_test()
returns trigger language plpgsql set search_path=pg_catalog,public,pg_temp
as $function$
begin
 if current_setting('test.fail_support_notification',true)='on' then
  raise exception 'TEST_SUPPORT_NOTIFICATION_FAILURE';
 end if;
 return new;
end;
$function$;
create trigger fail_support_notification_for_test
before insert on public.notifications
for each row execute function public.fail_support_notification_for_test();

-- Placeholder so the trigger can be installed before the migration replaces the function.
create or replace function public.notify_support_message_recipient()
returns trigger language plpgsql
as $function$ begin return new; end; $function$;

create trigger support_message_notification
after insert on public.support_messages
for each row execute function public.notify_support_message_recipient();
