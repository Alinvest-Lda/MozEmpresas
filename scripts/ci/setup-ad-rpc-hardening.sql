do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role; end if;
end;
$$;

create or replace function public.get_ad_decision(text, uuid, text, text, jsonb)
returns void language plpgsql as $ begin return; end $;

create or replace function public.record_ad_interest(text, uuid, text[], jsonb)
returns void language plpgsql as $ begin return; end $;
