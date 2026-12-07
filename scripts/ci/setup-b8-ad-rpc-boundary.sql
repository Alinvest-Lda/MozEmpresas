do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
end;$roles$;

create or replace function public.get_ad_decision(text,uuid,text,text,jsonb)
returns table(campaign_source text,campaign_id uuid,title text,headline text,body text,image_url text,target_url text,cta_label text,alt_text text,creative_type text,score numeric)
language sql as $$ select null::text,null::uuid,null::text,null::text,null::text,null::text,null::text,null::text,null::text,null::text,null::numeric where false $$;

create or replace function public.record_ad_interest(text,uuid,text[],jsonb)
returns void language sql as $$ select $$;

grant execute on function public.get_ad_decision(text,uuid,text,text,jsonb) to anon,authenticated,service_role;
grant execute on function public.record_ad_interest(text,uuid,text[],jsonb) to anon,authenticated,service_role;
