-- Connects offers, opportunities and people through the skills they share.
begin;

-- 1. Skills involved in an offer ----------------------------------------------
alter table public.listings add column if not exists skills text[] not null default '{}';
alter table public.listings drop constraint if exists listings_skills_size;
alter table public.listings add constraint listings_skills_size check (cardinality(skills) <= 20);
create index if not exists listings_skills_idx on public.listings using gin(skills);
-- Updates to offers are granted column by column.
grant update(skills) on public.listings to authenticated;

-- 2. People who fit an offer or an opportunity --------------------------------
-- Only profiles published on the web. With a company, its people are returned,
-- best match first; without one, at least one skill must be shared.
create or replace function public.matching_professionals(
  p_skills text[], p_business_id uuid default null, p_limit integer default 4
) returns table(user_id uuid, full_name text, location text, headline text, about text, skills text[],
  experience_summary text, business_name text, business_slug text, matched_skills text[])
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  with wanted as (select distinct lower(trim(s)) as skill from unnest(p_skills[1:20]) s where trim(s) <> '')
  select p.id, p.full_name, p.location, pp.headline, pp.about, pp.skills, pp.experience_summary, b.name, b.slug, m.matched
  from public.professional_profiles pp
  join public.profiles p on p.id = pp.user_id and p.account_status = 'ACTIVE'
  left join public.businesses b on b.id = pp.business_id and b.is_public and b.archived_at is null
    and (b.owner_id = p.id or exists (select 1 from public.business_members bm where bm.business_id = b.id and bm.user_id = p.id))
  cross join lateral (
    select coalesce(array_agg(s order by s), '{}') as matched from unnest(pp.skills) s where lower(trim(s)) in (select skill from wanted)
  ) m
  where pp.visibility = 'WEB' and length(trim(coalesce(p.full_name,''))) > 0
    and case when p_business_id is null then cardinality(m.matched) > 0 else b.id = p_business_id end
  order by cardinality(m.matched) desc, pp.updated_at desc, p.id
  limit least(greatest(coalesce(p_limit,4),1),12)
$$;
revoke all on function public.matching_professionals(text[],uuid,integer) from public;
grant execute on function public.matching_professionals(text[],uuid,integer) to anon, authenticated, service_role;

-- 3. Suggestions of people to connect with ------------------------------------
-- Every suggestion carries its reason. Whoever was already asked, in either
-- direction and with any outcome, is not suggested again.
create or replace function public.suggest_professionals(p_limit integer default 4)
returns table(user_id uuid, full_name text, location text, headline text, business_name text, visibility text,
  needed_skills text[], shared_skills text[], same_business boolean, same_location boolean)
language plpgsql stable security definer set search_path = pg_catalog, public, auth, pg_temp as $$
#variable_conflict use_column
declare v_actor uuid := auth.uid(); v_location text;
begin
  select lower(trim(p.location)) into v_location from public.profiles p where p.id = v_actor and p.account_status = 'ACTIVE';
  if not found then raise exception 'AUTHENTICATED_ACTIVE_ACCOUNT_REQUIRED' using errcode = '42501'; end if;
  return query
  with mine as (
    select distinct lower(trim(s)) as skill from public.professional_profiles pp, unnest(pp.skills) s where pp.user_id = v_actor
  ), needed as (
    select distinct lower(trim(s)) as skill from public.opportunities o, unnest(o.skills) s
    where o.owner_id = v_actor and o.status = 'PUBLISHED' and (o.closes_at is null or o.closes_at > now())
  ), companies as (
    select b.id from public.businesses b where b.owner_id = v_actor
    union select bm.business_id from public.business_members bm where bm.user_id = v_actor
  ), candidates as (
    select p.id, p.full_name, p.location, pp.headline, b.name, pp.visibility, pp.updated_at,
      (select coalesce(array_agg(s order by s), '{}') from unnest(pp.skills) s where lower(trim(s)) in (select skill from needed)) as needed_skills,
      (select coalesce(array_agg(s order by s), '{}') from unnest(pp.skills) s where lower(trim(s)) in (select skill from mine)) as shared_skills,
      coalesce(b.id in (select id from companies), false) as same_business,
      coalesce(v_location <> '' and lower(trim(p.location)) = v_location, false) as same_location
    from public.professional_profiles pp
    join public.profiles p on p.id = pp.user_id and p.account_status = 'ACTIVE'
    left join public.businesses b on b.id = pp.business_id and b.is_public and b.archived_at is null
      and (b.owner_id = p.id or exists (select 1 from public.business_members bm where bm.business_id = b.id and bm.user_id = p.id))
    where p.id <> v_actor and pp.visibility in ('WEB','PUBLIC') and pp.allow_connection_requests
      and length(trim(coalesce(p.full_name,''))) > 0
      and not exists (select 1 from public.professional_connections c
        where (c.requester_id = v_actor and c.recipient_id = p.id) or (c.recipient_id = v_actor and c.requester_id = p.id))
  )
  select c.id, c.full_name, c.location, c.headline, c.name, c.visibility, c.needed_skills, c.shared_skills, c.same_business, c.same_location
  from candidates c
  where cardinality(c.needed_skills) > 0 or cardinality(c.shared_skills) > 0 or c.same_business or c.same_location
  order by cardinality(c.needed_skills) * 4 + cardinality(c.shared_skills) * 2 + c.same_business::int * 2 + c.same_location::int desc, c.updated_at desc, c.id
  limit least(greatest(coalesce(p_limit,4),1),12);
end $$;
revoke all on function public.suggest_professionals(integer) from public, anon;
grant execute on function public.suggest_professionals(integer) to authenticated, service_role;

-- 4. History of the connections a person had ----------------------------------
create or replace function public.professional_connection_history(p_limit integer default 50)
returns table(connection_id uuid, full_name text, requested_by_me boolean, outcome text,
  requested_at timestamptz, accepted_at timestamptz, closed_at timestamptz)
language plpgsql stable security definer set search_path = pg_catalog, public, auth, pg_temp as $$
declare v_actor uuid := auth.uid();
begin
  if not exists (select 1 from public.profiles p where p.id = v_actor and p.account_status = 'ACTIVE') then
    raise exception 'AUTHENTICATED_ACTIVE_ACCOUNT_REQUIRED' using errcode = '42501';
  end if;
  return query
  select c.id, p.full_name, c.requester_id = v_actor,
    case when c.status = 'DECLINED' then 'DECLINED' when c.responded_at is null then 'WITHDRAWN' else 'ENDED' end,
    c.created_at, case when c.status = 'CANCELLED' then c.responded_at end, c.updated_at
  from public.professional_connections c
  left join public.profiles p on p.account_status = 'ACTIVE'
    and p.id = case when c.requester_id = v_actor then c.recipient_id else c.requester_id end
  where v_actor in (c.requester_id, c.recipient_id) and c.status in ('DECLINED','CANCELLED')
  order by c.updated_at desc, c.id
  limit least(greatest(coalesce(p_limit,50),1),100);
end $$;
revoke all on function public.professional_connection_history(integer) from public, anon;
grant execute on function public.professional_connection_history(integer) to authenticated, service_role;

-- 5. Structures without data that nothing uses any more -----------------------
-- No page, Edge Function, trigger, policy, view or other function refers to them
-- (docs/product/ecosystem-realignment.md). Tables are kept until their rows are known.
drop function if exists public.home_ad_slots();
drop function if exists public.respond_to_service_request_quote(uuid,text);
drop function if exists public.update_own_opportunity_application_submission(uuid,uuid,text);
drop function if exists public.record_mpesa_platform_service_failure(text,text,numeric,text,text);
drop function if exists public.admin_link_partner_business(uuid,uuid,text);
drop view if exists public.public_profiles;
commit;
