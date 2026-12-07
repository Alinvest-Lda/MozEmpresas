do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
end;
$roles$;

create schema if not exists private;
create table private.partner_access_grants(token_hash text primary key,email text not null,expires_at timestamptz not null,status text not null);
insert into private.partner_access_grants values
  (repeat('a',64),'invitee@example.org',now()+interval '1 day','PENDING'),
  (repeat('c',64),'expired@example.org',now()-interval '1 day','PENDING');

create or replace function public.partner_access_validate(p_token_hash text)
returns table(email text,expires_at timestamptz)
language plpgsql security definer
set search_path to public,private,pg_temp
as $function$
begin
  if p_token_hash is null or p_token_hash !~ '^[a-f0-9]{64}$' then return; end if;
  update private.partner_access_grants set status='EXPIRED'
    where token_hash=p_token_hash and status='PENDING' and expires_at<=now();
  return query select g.email,g.expires_at from private.partner_access_grants g
    where g.token_hash=p_token_hash and g.status='PENDING' and g.expires_at>now();
end;
$function$;
grant execute on function public.partner_access_validate(text) to public,anon,authenticated,service_role;
