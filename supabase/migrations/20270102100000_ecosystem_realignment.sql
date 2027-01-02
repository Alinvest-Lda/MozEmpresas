-- Realignment of the product model.
-- 1. The external partner portal is retired: drop the functions only it used and
--    the partner branch of the policies. Partner records, contracts, campaigns and
--    the membership history are kept; the team manages them in the backoffice.
-- 2. A professional can choose to be found by visitors without an account. The
--    existing choice ("PUBLIC") promised signed-in users only, so it stays as it is.
-- 3. People can be saved next to companies, offers and opportunities.
begin;
set local lock_timeout = '10s';

-- 1. Retired partner portal ---------------------------------------------------
drop policy if exists "partner owners create opportunities" on public.opportunities;
drop policy if exists "partner opportunities owner read" on public.opportunities;
drop policy if exists "published opportunities owner read" on public.opportunities;
create policy "published opportunities owner read" on public.opportunities for select to authenticated
using (status = 'PUBLISHED'::public.opportunity_status or owner_id = (select auth.uid()));

drop policy if exists "partner opportunity applications owner read" on public.opportunity_applications;
drop policy if exists "applicants read own opportunity applications" on public.opportunity_applications;
create policy "applicants read own opportunity applications" on public.opportunity_applications for select to authenticated
using (applicant_user_id = (select auth.uid()));

drop policy if exists "opportunity application events participant read" on public.opportunity_application_events;
create policy "opportunity application events participant read" on public.opportunity_application_events for select to authenticated
using (exists (
  select 1 from public.opportunity_applications a join public.opportunities o on o.id = a.opportunity_id
  where a.id = opportunity_application_events.application_id
    and (a.applicant_user_id = (select auth.uid()) or o.owner_id = (select auth.uid()) or (select public.is_super_admin()))
));

drop policy if exists "opportunity lifecycle history participants read" on public.opportunity_events;
create policy "opportunity lifecycle history participants read" on public.opportunity_events for select to authenticated
using (exists (
  select 1 from public.opportunities o where o.id = opportunity_events.opportunity_id
    and (o.owner_id = (select auth.uid()) or (select public.is_super_admin()))
));

drop policy if exists "publication attachments owner partner admin read" on public.publication_attachments;
drop policy if exists "publication attachments owner admin read" on public.publication_attachments;
create policy "publication attachments owner admin read" on public.publication_attachments for select to authenticated
using (resource_type = 'OPPORTUNITY' and exists (
  select 1 from public.opportunities o where o.id = publication_attachments.resource_id
    and (o.owner_id = (select auth.uid()) or (select public.is_super_admin()))
));

drop policy if exists "published opportunity attachments storage read" on storage.objects;
create policy "published opportunity attachments storage read" on storage.objects for select to anon, authenticated
using (bucket_id = 'publication-media' and (
  (storage.foldername(name))[1] = (select auth.uid())::text
  or exists (
    select 1 from public.publication_attachments pa join public.opportunities o on o.id = pa.resource_id
    where pa.storage_path = objects.name and pa.resource_type = 'OPPORTUNITY'
      and (o.status = 'PUBLISHED'::public.opportunity_status or o.owner_id = (select auth.uid()) or (select public.is_super_admin()))
  )
));

drop policy if exists "partner members read own financial documents" on public.financial_documents;
drop policy if exists "super admins read financial documents" on public.financial_documents;
create policy "super admins read financial documents" on public.financial_documents for select to authenticated
using ((select public.is_super_admin()));
drop policy if exists "partner members read own financial payments" on public.financial_payments;
drop policy if exists "super admins read financial payments" on public.financial_payments;
create policy "super admins read financial payments" on public.financial_payments for select to authenticated
using ((select public.is_super_admin()));

-- By name: the hosted database may hold older argument lists.
do $retire$
declare v record;
begin
  for v in select oid::regprocedure as signature from pg_proc
    where pronamespace = 'public'::regnamespace and proname in (
      'partner_ad_request','partner_save_opportunity_f377','admin_partner_access_members_list',
      'admin_partner_access_revoke','admin_update_partner_ad_product_credit_price',
      'current_partner_opportunity_role','current_partner_account_id')
  loop
    execute 'drop function ' || v.signature;
  end loop;
end
$retire$;

-- 2. Professional profiles ----------------------------------------------------
alter table public.professional_profiles drop constraint if exists professional_profiles_visibility_check;
alter table public.professional_profiles add constraint professional_profiles_visibility_check
  check (visibility in ('WEB','PUBLIC','NETWORK','PRIVATE'));

drop policy if exists professional_profiles_read on public.professional_profiles;
create policy professional_profiles_read on public.professional_profiles for select to authenticated
using (
  user_id = (select auth.uid())
  or (visibility in ('WEB','PUBLIC') and exists (
    select 1 from public.profiles p where p.id = professional_profiles.user_id and p.account_status = 'ACTIVE'))
  or (visibility = 'NETWORK' and exists (
    select 1 from public.professional_connections c where c.status = 'ACCEPTED'
      and ((c.requester_id = (select auth.uid()) and c.recipient_id = professional_profiles.user_id)
        or (c.recipient_id = (select auth.uid()) and c.requester_id = professional_profiles.user_id))))
);

-- Only what the person chose to publish: no email, phone or connections. The
-- company is shown while the person still belongs to it.
create or replace function public.public_professionals(
  p_query text default null, p_business_id uuid default null, p_user_id uuid default null, p_limit integer default 24,
  p_location text default null
) returns table(user_id uuid, full_name text, location text, headline text, about text, skills text[],
  experience_summary text, business_name text, business_slug text)
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  with input as (
    select '%' || regexp_replace(trim(left(coalesce(p_query,''),100)), '([\\%_])', '\\\1', 'g') || '%' as pattern,
      '%' || regexp_replace(trim(left(coalesce(p_location,''),100)), '([\\%_])', '\\\1', 'g') || '%' as place
  )
  select p.id, p.full_name, p.location, pp.headline, pp.about, pp.skills, pp.experience_summary, b.name, b.slug
  from public.professional_profiles pp
  join public.profiles p on p.id = pp.user_id and p.account_status = 'ACTIVE'
  left join public.businesses b on b.id = pp.business_id and b.is_public and b.archived_at is null
    and (b.owner_id = p.id or exists (select 1 from public.business_members bm where bm.business_id = b.id and bm.user_id = p.id))
  cross join input i
  where pp.visibility = 'WEB' and length(trim(coalesce(p.full_name,''))) > 0
    and (p_user_id is null or p.id = p_user_id)
    and (p_business_id is null or b.id = p_business_id)
    and (i.place = '%%' or p.location ilike i.place)
    and (i.pattern = '%%' or p.full_name ilike i.pattern or pp.headline ilike i.pattern or pp.about ilike i.pattern
      or p.location ilike i.pattern or b.name ilike i.pattern
      or exists (select 1 from unnest(pp.skills) s where s ilike i.pattern))
  order by pp.updated_at desc, p.id
  limit least(greatest(coalesce(p_limit,24),1),48)
$$;
revoke all on function public.public_professionals(text,uuid,uuid,integer,text) from public;
grant execute on function public.public_professionals(text,uuid,uuid,integer,text) to anon, authenticated, service_role;

create or replace function public.search_professional_network_f377(p_query text default null, p_limit integer default 30)
returns table(user_id uuid, full_name text, location text, bio text, headline text, about text, skills text[],
  experience_summary text, business_id uuid, business_name text, visibility text, connection_status text, connection_id uuid)
language plpgsql security definer set search_path = pg_catalog, public, auth, pg_temp as $$
declare v_actor uuid := auth.uid(); v_query text := nullif(regexp_replace(trim(coalesce(p_query,'')), '([\\%_])', '\\\1', 'g'),'');
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.account_status='ACTIVE') then
    raise exception 'AUTHENTICATED_ACTIVE_ACCOUNT_REQUIRED' using errcode='42501';
  end if;
  return query
  select p.id,p.full_name,p.location,p.bio,pp.headline,pp.about,pp.skills,pp.experience_summary,
    b.id,b.name,pp.visibility,c.status,c.id
  from public.professional_profiles pp
  join public.profiles p on p.id=pp.user_id and p.account_status='ACTIVE'
  left join public.businesses b on b.id=pp.business_id and b.is_public=true and b.archived_at is null
    and (b.owner_id=p.id or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=p.id))
  left join lateral (
    select pc.status,pc.id
    from public.professional_connections pc
    where (pc.requester_id=v_actor and pc.recipient_id=p.id)
       or (pc.recipient_id=v_actor and pc.requester_id=p.id)
    order by pc.created_at desc limit 1
  ) c on true
  where p.id<>v_actor
    and (pp.visibility in ('WEB','PUBLIC') or (pp.visibility='NETWORK' and c.status='ACCEPTED'))
    and (v_query is null or
      coalesce(p.full_name,'') ilike '%'||v_query||'%'
      or coalesce(p.location,'') ilike '%'||v_query||'%'
      or coalesce(pp.headline,'') ilike '%'||v_query||'%'
      or coalesce(pp.about,'') ilike '%'||v_query||'%'
      or coalesce(b.name,'') ilike '%'||v_query||'%'
      or exists(select 1 from unnest(pp.skills) s where s ilike '%'||v_query||'%'))
  order by case when c.status='ACCEPTED' then 0 else 1 end,pp.updated_at desc
  limit least(greatest(coalesce(p_limit,30),1),50);
end;
$$;
revoke all on function public.search_professional_network_f377(text,integer) from public, anon;
grant execute on function public.search_professional_network_f377(text,integer) to authenticated, service_role;

-- 3. Saved people -------------------------------------------------------------
alter table public.user_favorites drop constraint if exists user_favorites_entity_type_check;
alter table public.user_favorites add constraint user_favorites_entity_type_check
  check (entity_type in ('business','listing','opportunity','professional'));

-- 4. Ending a connection ------------------------------------------------------
create or replace function public.guard_professional_connection_update_f377()
returns trigger language plpgsql set search_path=pg_catalog,public,auth,pg_temp as $$
begin
  if new.requester_id is distinct from old.requester_id
    or new.recipient_id is distinct from old.recipient_id
    or new.message is distinct from old.message
    or new.created_at is distinct from old.created_at then
    raise exception 'PROFESSIONAL_CONNECTION_IDENTITY_IMMUTABLE' using errcode='23514';
  end if;
  -- Either person may end an accepted connection, and nothing else about it changes.
  if old.status='ACCEPTED' and new.status='CANCELLED' and auth.uid() in (old.requester_id,old.recipient_id) then
    new.responded_at:=old.responded_at;
    new.updated_at:=now();
    return new;
  end if;
  if old.status<>'PENDING' then
    raise exception 'PROFESSIONAL_CONNECTION_TERMINAL_STATE' using errcode='23514';
  end if;
  if auth.uid()=old.recipient_id then
    if new.status not in ('ACCEPTED','DECLINED') then
      raise exception 'INVALID_PROFESSIONAL_CONNECTION_RESPONSE' using errcode='23514';
    end if;
    new.responded_at:=now();
  elsif auth.uid()=old.requester_id then
    if new.status<>'CANCELLED' then
      raise exception 'INVALID_PROFESSIONAL_CONNECTION_CANCELLATION' using errcode='23514';
    end if;
    new.responded_at:=null;
  else
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  new.updated_at:=now();
  return new;
end $$;
revoke all on function public.guard_professional_connection_update_f377() from public,anon,authenticated;

create or replace function public.end_professional_connection(p_connection_id uuid)
returns void language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp as $$
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and account_status='ACTIVE') then
    raise exception 'AUTHENTICATED_ACTIVE_ACCOUNT_REQUIRED' using errcode='42501';
  end if;
  update public.professional_connections set status='CANCELLED'
  where id=p_connection_id and status='ACCEPTED' and auth.uid() in (requester_id,recipient_id);
  if not found then raise exception 'PROFESSIONAL_CONNECTION_NOT_FOUND' using errcode='P0002'; end if;
end $$;
revoke all on function public.end_professional_connection(uuid) from public, anon;
grant execute on function public.end_professional_connection(uuid) to authenticated, service_role;

-- 5. Skills an opportunity asks for -------------------------------------------
alter table public.opportunities add column if not exists skills text[] not null default '{}';
alter table public.opportunities drop constraint if exists opportunities_skills_size;
alter table public.opportunities add constraint opportunities_skills_size check (cardinality(skills) <= 20);
create index if not exists opportunities_skills_idx on public.opportunities using gin(skills);
commit;
