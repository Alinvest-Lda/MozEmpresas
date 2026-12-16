-- Isolated fixture for service-request status timeline tests.
create schema if not exists auth;
create table if not exists auth.users(id uuid primary key);
create table public.businesses(id uuid primary key, owner_id uuid);
create table public.business_members(business_id uuid not null, user_id uuid not null, role text);
do $$ begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $$;
create or replace function auth.uid() returns uuid language sql stable as $$ select null::uuid $$;
create table public.platform_services(id uuid primary key, name text not null);
create table public.service_requests(
 id uuid primary key default gen_random_uuid(),
 service_id uuid not null references public.platform_services(id),
 requester_user_id uuid,
 requester_business_id uuid,
 status text not null
);
create table public.service_request_status_events(
 id uuid primary key default gen_random_uuid(),
 service_request_id uuid not null references public.service_requests(id) on delete cascade,
 actor_user_id uuid,
 from_status text,
 to_status text not null,
 created_at timestamptz not null default now()
);
create table public.notifications(
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null,
 type text not null,
 title text not null,
 body text not null,
 resource_type text not null,
 resource_id uuid not null
);
create table public.notification_delivery_failures (
 id bigint generated always as identity primary key,
 domain text not null,
 source text not null,
 resource_type text not null,
 resource_id uuid not null,
 sqlstate text,
 created_at timestamptz not null default now()
);
create or replace function public.record_notification_delivery_failure(
 p_domain text,p_source text,p_resource_type text,p_resource_id uuid,p_sqlstate text
) returns void language plpgsql as $function$
begin
 insert into public.notification_delivery_failures(domain,source,resource_type,resource_id,sqlstate)
 values(p_domain,p_source,p_resource_type,p_resource_id,p_sqlstate);
end;
$function$;

create or replace function public.fail_service_notification_insert()
returns trigger language plpgsql as $function$
begin
 raise exception 'simulated notification transport failure';
end;
$function$;
