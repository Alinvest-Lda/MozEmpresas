do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
end;$roles$;

create schema if not exists auth;
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create table public.ad_rpc_identity_probe(source text not null,user_id uuid);

create or replace function public.get_ad_decision(
  p_visitor_key text,p_user_id uuid,p_surface text,p_slot text,p_context jsonb
) returns table(campaign_source text,campaign_id uuid,title text,headline text,body text,image_url text,target_url text,cta_label text,alt_text text,creative_type text,score numeric)
language plpgsql as $$
begin
  insert into public.ad_rpc_identity_probe(source,user_id) values('decision',auth.uid());
  return;
end;$$;

create or replace function public.record_ad_interest(
  p_visitor_key text,p_user_id uuid,p_interests text[],p_context jsonb
) returns void language plpgsql as $$
begin
  insert into public.ad_rpc_identity_probe(source,user_id) values('interest',auth.uid());
end;$$;

grant execute on function public.get_ad_decision(text,uuid,text,text,jsonb) to anon,authenticated,service_role;
grant execute on function public.record_ad_interest(text,uuid,text[],jsonb) to anon,authenticated,service_role;

create or replace function public.partner_relationship_action_history_immutable_f365()
returns trigger language plpgsql as $$ begin return new; end;$$;
create or replace function public.prevent_partner_ad_adjustment_mutation()
returns trigger language plpgsql as $$ begin return new; end;$$;
create or replace function public.prevent_platform_service_adjustment_mutation()
returns trigger language plpgsql as $$ begin return new; end;$$;
create or replace function public.validate_ad_delivery_campaign_reference()
returns trigger language plpgsql as $$ begin return new; end;$$;

grant execute on function public.partner_relationship_action_history_immutable_f365() to anon,authenticated,service_role;
grant execute on function public.prevent_partner_ad_adjustment_mutation() to anon,authenticated,service_role;
grant execute on function public.prevent_platform_service_adjustment_mutation() to anon,authenticated,service_role;
grant execute on function public.validate_ad_delivery_campaign_reference() to anon,authenticated,service_role;
