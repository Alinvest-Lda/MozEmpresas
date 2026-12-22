-- Isolated fixture for the full B8-T05 service-request lifecycle.
create schema if not exists auth;
create table auth.users(id uuid primary key);
do $$ begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $$;

create or replace function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;

create table public.businesses(
 id uuid primary key, owner_id uuid, archived_at timestamptz
);
create table public.business_members(
 business_id uuid not null, user_id uuid not null, role text not null
);
create table public.platform_members(
 user_id uuid primary key references auth.users(id),
 active boolean not null default true,
 role text not null
);
create table public.platform_services(
 id uuid primary key, name text not null
);
create table public.service_requests(
 id uuid primary key default gen_random_uuid(),
 service_id uuid not null references public.platform_services(id),
 requester_user_id uuid,
 requester_business_id uuid,
 status text not null,
 requested_price numeric(14,2),
 currency text not null default 'MZN',
 updated_at timestamptz not null default now()
);
create table public.notifications(
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null,
 type text not null,
 title text not null,
 body text not null,
 resource_type text not null,
 resource_id uuid not null,
 created_at timestamptz not null default now()
);
create table public.notification_delivery_failures(
 id bigint generated always as identity primary key,
 domain text not null,
 source text not null,
 resource_type text not null,
 resource_id uuid not null,
 sqlstate text,
 created_at timestamptz not null default now()
);

-- Model the obsolete public RPC grant so the forward migration proves it is revoked.
create or replace function public.respond_to_service_request_quote(p_request_id uuid,p_decision text)
returns jsonb language sql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $function$ select jsonb_build_object('request_id',p_request_id,'decision',p_decision) $function$;
grant execute on function public.respond_to_service_request_quote(uuid,text) to authenticated;

create or replace function public.is_super_admin()
returns boolean language sql stable security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
 select exists(
  select 1 from public.platform_members pm
  where pm.user_id=auth.uid() and pm.active=true and pm.role='super_admin'
 )
$$;

create or replace function public.record_notification_delivery_failure(
 p_domain text,p_source text,p_resource_type text,p_resource_id uuid,p_sqlstate text
) returns void language plpgsql
as $function$
begin
 insert into public.notification_delivery_failures(domain,source,resource_type,resource_id,sqlstate)
 values(p_domain,p_source,p_resource_type,p_resource_id,p_sqlstate);
end;
$function$;
