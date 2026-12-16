do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role; end if;
end;
$$;

create or replace function public.home_ad_slots()
returns table(campaign_id uuid, title text)
language sql
stable
security definer
set search_path = public, pg_temp
as 'select null::uuid, null::text where false';
