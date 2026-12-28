-- Private corporate recommendations and shareable capability-profile snapshots.
-- All state transitions are server-side RPCs; no direct client writes are granted.

create table public.business_recommendations (
  id uuid primary key default gen_random_uuid(),
  beneficiary_business_id uuid not null references public.businesses(id) on delete restrict,
  recommender_business_id uuid references public.businesses(id) on delete restrict,
  invited_email text,
  invitation_token_hash text,
  invitation_expires_at timestamptz,
  relationship_description text not null check (char_length(btrim(relationship_description)) between 8 and 1000),
  proposed_text text,
  approved_text text,
  approved_document_path text,
  share_in_capability_profile boolean not null default false,
  status text not null default 'pending' check (status in ('pending','approved','revoked','declined')),
  approved_by uuid references auth.users(id),
  approved_at timestamptz,
  approved_version integer not null default 0 check (approved_version >= 0),
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (
    (recommender_business_id is not null and invited_email is null and invitation_token_hash is null and invitation_expires_at is null)
    or (recommender_business_id is null and invited_email is not null and invitation_token_hash is not null and invitation_expires_at is not null)
  ),
  check (status <> 'approved' or (approved_by is not null and approved_at is not null
    and approved_version > 0 and ((approved_text is not null and char_length(btrim(approved_text)) >= 30)
      or approved_document_path is not null)))
);
create unique index business_recommendations_pair_unique
  on public.business_recommendations(beneficiary_business_id,recommender_business_id)
  where recommender_business_id is not null;
create unique index business_recommendations_invited_email_unique
  on public.business_recommendations(beneficiary_business_id,lower(invited_email))
  where recommender_business_id is null;
create index business_recommendations_beneficiary_status_idx
  on public.business_recommendations(beneficiary_business_id,status,created_at desc);
create unique index business_recommendations_invite_hash_unique
  on public.business_recommendations(invitation_token_hash) where invitation_token_hash is not null;

create table public.business_recommendation_events (
  id uuid primary key default gen_random_uuid(),
  recommendation_id uuid not null references public.business_recommendations(id) on delete restrict,
  event_type text not null check (event_type in ('requested','invitation_accepted','approved_text','document_uploaded','collected','revoked','declined')),
  actor_user_id uuid references auth.users(id),
  version integer,
  details jsonb not null default '{}'::jsonb,
  occurred_at timestamptz not null default now()
);
create index business_recommendation_events_history_idx
  on public.business_recommendation_events(recommendation_id,occurred_at desc);

create table public.business_capability_profile_shares (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete restrict,
  token_hash text not null unique,
  snapshot jsonb not null check (jsonb_typeof(snapshot)='object' and snapshot::text !~* '"owner"'),
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  expires_at timestamptz,
  revoked_at timestamptz
);
create index business_capability_profile_shares_business_idx
  on public.business_capability_profile_shares(business_id,created_at desc);

create table public.business_capability_profile_share_events (
  id uuid primary key default gen_random_uuid(),
  share_id uuid not null references public.business_capability_profile_shares(id) on delete restrict,
  event_type text not null check (event_type in ('created','accessed','revoked')),
  actor_user_id uuid references auth.users(id),
  occurred_at timestamptz not null default now()
);
create index business_capability_profile_share_events_history_idx
  on public.business_capability_profile_share_events(share_id,occurred_at desc);

-- Business managers may inspect their own trust tags (including for gated features);
-- the public policy from the trust-status foundation remains separately restricted.
drop policy if exists business_special_tags_business_manager_read on public.business_special_tags;
create policy business_special_tags_business_manager_read on public.business_special_tags
for select to authenticated using (
  exists (select 1 from public.businesses b where b.id=business_id and
    (b.owner_id=(select auth.uid()) or exists (select 1 from public.business_members bm
      where bm.business_id=b.id and bm.user_id=(select auth.uid())
        and bm.role in ('owner','admin','operator'))))
);

alter table public.business_recommendations enable row level security;
alter table public.business_recommendation_events enable row level security;
alter table public.business_capability_profile_shares enable row level security;
alter table public.business_capability_profile_share_events enable row level security;

create policy business_recommendations_party_read on public.business_recommendations
for select to authenticated using (
  exists (select 1 from public.businesses b where b.id=beneficiary_business_id and
    (b.owner_id=(select auth.uid()) or exists (select 1 from public.business_members bm
      where bm.business_id=b.id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))))
  or exists (select 1 from public.businesses b where b.id=recommender_business_id and
    (b.owner_id=(select auth.uid()) or exists (select 1 from public.business_members bm
      where bm.business_id=b.id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))))
);
create policy business_recommendation_events_party_read on public.business_recommendation_events
for select to authenticated using (
  exists (select 1 from public.business_recommendations r join public.businesses b on b.id=r.beneficiary_business_id
    where r.id=recommendation_id and (b.owner_id=(select auth.uid()) or exists (
      select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid())
        and bm.role in ('owner','admin','operator'))))
  or exists (select 1 from public.business_recommendations r join public.businesses b on b.id=r.recommender_business_id
    where r.id=recommendation_id and (b.owner_id=(select auth.uid()) or exists (
      select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid())
        and bm.role in ('owner','admin','operator'))))
);
create policy business_capability_profile_shares_manager_read on public.business_capability_profile_shares
for select to authenticated using (
  exists (select 1 from public.businesses b where b.id=business_id and
    (b.owner_id=(select auth.uid()) or exists (select 1 from public.business_members bm
      where bm.business_id=b.id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))))
);
create policy business_capability_profile_share_events_manager_read on public.business_capability_profile_share_events
for select to authenticated using (
  exists(select 1 from public.business_capability_profile_shares s join public.businesses b on b.id=s.business_id
    where s.id=share_id and (b.owner_id=(select auth.uid()) or exists(
      select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid())
        and bm.role in ('owner','admin','operator'))))
);

revoke all on public.business_recommendations,public.business_recommendation_events,
  public.business_capability_profile_shares,public.business_capability_profile_share_events from anon,authenticated;
grant select on public.business_recommendations,public.business_recommendation_events,
  public.business_capability_profile_shares,public.business_capability_profile_share_events to authenticated;

create function public.create_business_recommendation_request(
  p_beneficiary_business_id uuid,p_recommender_business_id uuid,p_invited_email text,
  p_invitation_token_hash text,p_invitation_expires_at timestamptz,
  p_relationship_description text,p_proposed_text text
) returns uuid language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid(); v_id uuid; v_target text;
begin
  if v_actor is null or not exists(select 1 from public.businesses b
    where b.id=p_beneficiary_business_id and b.archived_at is null
      and (b.owner_id=v_actor or exists(select 1 from public.business_members bm
        where bm.business_id=b.id and bm.user_id=v_actor and bm.role in ('owner','admin','operator')))
      and exists(select 1 from public.business_special_tags t
        where t.business_id=b.id and t.tag_key='certified' and t.status='active')) then
    raise exception 'CERTIFIED_BUSINESS_REQUIRED' using errcode='42501';
  end if;
  if p_recommender_business_id=p_beneficiary_business_id then
    raise exception 'SELF_RECOMMENDATION_NOT_ALLOWED' using errcode='22023';
  end if;
  if p_recommender_business_id is null then
    if p_invited_email is null or char_length(p_invited_email)>320
      or p_invited_email !~ '^[^[:space:]@]+@[^[:space:]@]+$'
      or p_invitation_token_hash !~ '^[0-9a-f]{64}$'
      or p_invitation_expires_at is null or p_invitation_expires_at<=now() then
      raise exception 'INVALID_EXTERNAL_INVITATION' using errcode='22023';
    end if;
  elsif p_invited_email is not null or p_invitation_token_hash is not null or p_invitation_expires_at is not null then
    raise exception 'INVALID_RECOMMENDER_TARGET' using errcode='22023';
  elsif not exists(select 1 from public.businesses b where b.id=p_recommender_business_id and b.archived_at is null) then
    raise exception 'RECOMMENDER_NOT_FOUND' using errcode='P0002';
  end if;
  v_target:=coalesce(p_recommender_business_id::text,lower(btrim(p_invited_email)));
  perform pg_advisory_xact_lock(hashtextextended(p_beneficiary_business_id::text||':'||v_target,0));
  if p_recommender_business_id is not null then
    select r.id into v_id from public.business_recommendations r
      where r.beneficiary_business_id=p_beneficiary_business_id
        and r.recommender_business_id=p_recommender_business_id limit 1;
  else
    select r.id into v_id from public.business_recommendations r
      where r.beneficiary_business_id=p_beneficiary_business_id
        and r.recommender_business_id is null and lower(r.invited_email)=lower(btrim(p_invited_email)) limit 1;
  end if;
  if v_id is not null then return v_id; end if;
  if char_length(btrim(coalesce(p_relationship_description,''))) not between 8 and 1000 then
    raise exception 'INVALID_RELATIONSHIP_DESCRIPTION' using errcode='22023';
  end if;
  if p_proposed_text is not null and char_length(p_proposed_text)>12000 then
    raise exception 'PROPOSED_TEXT_TOO_LONG' using errcode='22023';
  end if;
  insert into public.business_recommendations(beneficiary_business_id,recommender_business_id,invited_email,
    invitation_token_hash,invitation_expires_at,relationship_description,proposed_text,created_by)
  values(p_beneficiary_business_id,p_recommender_business_id,lower(nullif(btrim(p_invited_email),'')),
    p_invitation_token_hash,p_invitation_expires_at,btrim(p_relationship_description),nullif(btrim(p_proposed_text),''),v_actor)
  returning id into v_id;
  insert into public.business_recommendation_events(recommendation_id,event_type,actor_user_id)
    values(v_id,'requested',v_actor);
  return v_id;
end;
$$;

create function public.accept_business_recommendation_invitation(p_token_hash text,p_recommender_business_id uuid)
returns uuid language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid(); v_id uuid; v_email text:=lower(coalesce(auth.jwt()->>'email',''));
begin
  if v_actor is null or p_token_hash is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
  if not exists(select 1 from public.businesses b where b.id=p_recommender_business_id and b.archived_at is null
    and (b.owner_id=v_actor or exists(select 1 from public.business_members bm where bm.business_id=b.id
      and bm.user_id=v_actor and bm.role in ('owner','admin')))) then
    raise exception 'RECOMMENDER_BUSINESS_ACCESS_REQUIRED' using errcode='42501';
  end if;
  update public.business_recommendations r set recommender_business_id=p_recommender_business_id,
    invited_email=null,invitation_token_hash=null,invitation_expires_at=null,updated_at=now()
  where r.invitation_token_hash=p_token_hash and r.status='pending' and r.invitation_expires_at>now()
    and r.invited_email=v_email
    and not exists(select 1 from public.business_recommendations x
      where x.beneficiary_business_id=r.beneficiary_business_id and x.recommender_business_id=p_recommender_business_id)
  returning r.id into v_id;
  if v_id is null then raise exception 'INVITATION_INVALID_OR_EXPIRED' using errcode='22023'; end if;
  insert into public.business_recommendation_events(recommendation_id,event_type,actor_user_id)
    values(v_id,'invitation_accepted',v_actor);
  return v_id;
end;
$$;

create function public.respond_to_business_recommendation(
  p_recommendation_id uuid,p_decision text,p_approved_text text,p_document_path text,
  p_share_in_capability_profile boolean default false
) returns integer language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid(); v_recommender uuid; v_version integer;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
  if p_decision is null or p_decision not in ('approve_text','upload_document','decline') then
    raise exception 'INVALID_RECOMMENDATION_DECISION' using errcode='22023';
  end if;
  select recommender_business_id into v_recommender from public.business_recommendations
    where id=p_recommendation_id and status='pending' for update;
  if v_recommender is null or not exists(select 1 from public.businesses b where b.id=v_recommender
    and (b.owner_id=v_actor or exists(select 1 from public.business_members bm where bm.business_id=b.id
      and bm.user_id=v_actor and bm.role in ('owner','admin')))) then
    raise exception 'RECOMMENDER_APPROVAL_ACCESS_REQUIRED' using errcode='42501';
  end if;
  if p_decision='decline' then
    update public.business_recommendations set status='declined',updated_at=now() where id=p_recommendation_id;
    insert into public.business_recommendation_events(recommendation_id,event_type,actor_user_id)
      values(p_recommendation_id,'declined',v_actor);
    return 0;
  end if;
  if p_decision='approve_text' and char_length(btrim(coalesce(p_approved_text,''))) not between 30 and 12000 then
    raise exception 'APPROVED_TEXT_LENGTH_INVALID' using errcode='22023';
  end if;
  if p_decision='upload_document' and (p_document_path is null
    or p_document_path not like 'recommendations/%'
    or split_part(p_document_path,'/',2)<>p_recommendation_id::text
    or not exists(select 1 from storage.objects o where o.bucket_id='business-recommendations' and o.name=p_document_path)) then
    raise exception 'PRIVATE_RECOMMENDATION_DOCUMENT_REQUIRED' using errcode='22023';
  end if;
  if (p_decision='approve_text' and p_document_path is not null)
    or (p_decision='upload_document' and p_approved_text is not null) then
    raise exception 'AMBIGUOUS_RECOMMENDATION_CONTENT' using errcode='22023';
  end if;
  update public.business_recommendations set status='approved',
    approved_text=case when p_decision='approve_text' then btrim(p_approved_text) else null end,
    approved_document_path=case when p_decision='upload_document' then p_document_path else null end,
    share_in_capability_profile=case when p_decision='approve_text' then coalesce(p_share_in_capability_profile,false) else false end,
    approved_by=v_actor,approved_at=now(),approved_version=approved_version+1,updated_at=now()
  where id=p_recommendation_id returning approved_version into v_version;
  insert into public.business_recommendation_events(recommendation_id,event_type,actor_user_id,version)
    values(p_recommendation_id,case when p_decision='approve_text' then 'approved_text' else 'document_uploaded' end,v_actor,v_version);
  return v_version;
end;
$$;

create function public.collect_business_recommendation(p_recommendation_id uuid)
returns table(approved_text text,approved_document_path text,approved_version integer)
language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid(); v_version integer;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
  return query update public.business_recommendations r set updated_at=now()
    where r.id=p_recommendation_id and r.status='approved'
      and exists(select 1 from public.businesses b where b.id=r.beneficiary_business_id
        and (b.owner_id=v_actor or exists(select 1 from public.business_members bm where bm.business_id=b.id
          and bm.user_id=v_actor and bm.role in ('owner','admin','operator'))))
    returning r.approved_text,r.approved_document_path,r.approved_version;
  if not found then raise exception 'APPROVED_RECOMMENDATION_NOT_AVAILABLE' using errcode='42501'; end if;
  select r.approved_version into v_version from public.business_recommendations r where r.id=p_recommendation_id;
  insert into public.business_recommendation_events(recommendation_id,event_type,actor_user_id,version)
    values(p_recommendation_id,'collected',v_actor,v_version);
end;
$$;

create function public.revoke_business_recommendation(p_recommendation_id uuid,p_reason text)
returns void language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid();
begin
  if v_actor is null or char_length(btrim(coalesce(p_reason,''))) not between 8 and 500 then
    raise exception 'INVALID_REVOCATION' using errcode='22023';
  end if;
  update public.business_recommendations r set status='revoked',updated_at=now()
    where r.id=p_recommendation_id and r.status='approved'
      and exists(select 1 from public.businesses b where b.id=r.recommender_business_id
        and (b.owner_id=v_actor or exists(select 1 from public.business_members bm where bm.business_id=b.id
          and bm.user_id=v_actor and bm.role in ('owner','admin'))));
  if not found then raise exception 'RECOMMENDER_REVOCATION_ACCESS_REQUIRED' using errcode='42501'; end if;
  insert into public.business_recommendation_events(recommendation_id,event_type,actor_user_id,details)
    values(p_recommendation_id,'revoked',v_actor,jsonb_build_object('reason',btrim(p_reason)));
end;
$$;

create function public.create_business_capability_profile_share(
  p_business_id uuid,p_token_hash text,p_expires_at timestamptz
) returns uuid language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid(); v_id uuid; v_snapshot jsonb;
begin
  if v_actor is null or not exists(select 1 from public.businesses b where b.id=p_business_id
    and b.archived_at is null and b.is_public=true
    and (b.owner_id=v_actor or exists(select 1 from public.business_members bm
      where bm.business_id=b.id and bm.user_id=v_actor and bm.role in ('owner','admin','operator')))
    and exists(select 1 from public.business_special_tags t where t.business_id=b.id
      and t.tag_key='certified' and t.status='active')) then
    raise exception 'CERTIFIED_PUBLIC_BUSINESS_REQUIRED' using errcode='42501';
  end if;
  if p_token_hash is null or p_token_hash !~ '^[0-9a-f]{64}$'
    or (p_expires_at is not null and p_expires_at<=now()) then
    raise exception 'INVALID_CAPABILITY_PROFILE_SHARE' using errcode='22023';
  end if;

  select jsonb_build_object(
    'business_name',b.name,
    'description',b.description,
    'category',bc.name,
    'location',b.location,
    'contacts',jsonb_build_object('phone',b.phone,'email',b.email,'website',b.website),
    'trust_statuses',coalesce((
      select jsonb_agg(t.tag_key order by t.tag_key) from public.business_special_tags t
      where t.business_id=b.id and t.status='active'
        and t.tag_key in ('partner','sponsor','verified','certified')
    ),'[]'::jsonb),
    'recommendations',coalesce((
      select jsonb_agg(jsonb_build_object(
        'issuer',rb.name,'text',r.approved_text,'version',r.approved_version
      ) order by r.created_at desc)
      from public.business_recommendations r
      join public.businesses rb on rb.id=r.recommender_business_id
      where r.beneficiary_business_id=b.id and r.status='approved'
        and r.share_in_capability_profile=true and r.approved_text is not null
    ),'[]'::jsonb),
    'updated_at',now(),
    'public_url','/empresas/'||b.slug,
    'logo_url',b.logo_url,
    'cover_url',b.cover_url
  ) into v_snapshot
  from public.businesses b
  left join public.business_categories bc on bc.id=b.category_id
  where b.id=p_business_id;

  if v_snapshot is null or v_snapshot::text ~* '"owner"' then
    raise exception 'INVALID_CAPABILITY_PROFILE_SNAPSHOT' using errcode='22023';
  end if;
  insert into public.business_capability_profile_shares(business_id,token_hash,snapshot,created_by,expires_at)
    values(p_business_id,p_token_hash,v_snapshot,v_actor,p_expires_at) returning id into v_id;
  insert into public.business_capability_profile_share_events(share_id,event_type,actor_user_id)
    values(v_id,'created',v_actor);
  return v_id;
end;
$$;

create function public.read_business_capability_profile_share(p_token_hash text)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $$
declare v_snapshot jsonb; v_share_id uuid; v_business_id uuid;
begin
  select s.id,s.business_id,s.snapshot into v_share_id,v_business_id,v_snapshot
  from public.business_capability_profile_shares s
  join public.businesses b on b.id=s.business_id
  where s.token_hash=p_token_hash and s.revoked_at is null
    and (s.expires_at is null or s.expires_at>now()) and b.is_public=true and b.archived_at is null
    and exists(select 1 from public.business_special_tags t where t.business_id=b.id
      and t.tag_key='certified' and t.status='active') limit 1;
  if v_share_id is null then return null; end if;

  -- Trust states and recommendations are refreshed at read time so revocations
  -- by the issuing business are effective on every previously shared link.
  v_snapshot := v_snapshot || jsonb_build_object(
    'trust_statuses',coalesce((
      select jsonb_agg(t.tag_key order by t.tag_key) from public.business_special_tags t
      where t.business_id=v_business_id and t.status='active'
        and t.tag_key in ('partner','sponsor','verified','certified')
    ),'[]'::jsonb),
    'recommendations',coalesce((
      select jsonb_agg(jsonb_build_object(
        'issuer',rb.name,'text',r.approved_text,'version',r.approved_version
      ) order by r.created_at desc)
      from public.business_recommendations r
      join public.businesses rb on rb.id=r.recommender_business_id
      where r.beneficiary_business_id=v_business_id and r.status='approved'
        and r.share_in_capability_profile=true and r.approved_text is not null
    ),'[]'::jsonb)
  );
  insert into public.business_capability_profile_share_events(share_id,event_type)
    values(v_share_id,'accessed');
  return v_snapshot;
end;
$$;

create function public.revoke_business_capability_profile_share(p_share_id uuid)
returns void language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid();
begin
  update public.business_capability_profile_shares s set revoked_at=now()
    where s.id=p_share_id and s.revoked_at is null and exists(select 1 from public.businesses b
      where b.id=s.business_id and (b.owner_id=v_actor or exists(select 1 from public.business_members bm
        where bm.business_id=b.id and bm.user_id=v_actor and bm.role in ('owner','admin','operator'))));
  if not found then raise exception 'PROFILE_SHARE_NOT_FOUND_OR_FORBIDDEN' using errcode='42501'; end if;
  insert into public.business_capability_profile_share_events(share_id,event_type,actor_user_id)
    values(p_share_id,'revoked',v_actor);
end;
$$;

revoke all on function public.create_business_recommendation_request(uuid,uuid,text,text,timestamptz,text,text) from public,anon;
revoke all on function public.accept_business_recommendation_invitation(text,uuid) from public,anon;
revoke all on function public.respond_to_business_recommendation(uuid,text,text,text,boolean) from public,anon;
revoke all on function public.collect_business_recommendation(uuid) from public,anon;
revoke all on function public.revoke_business_recommendation(uuid,text) from public,anon;
revoke all on function public.create_business_capability_profile_share(uuid,text,timestamptz) from public,anon;
revoke all on function public.read_business_capability_profile_share(text) from public,anon;
revoke all on function public.revoke_business_capability_profile_share(uuid) from public,anon;
grant execute on function public.create_business_recommendation_request(uuid,uuid,text,text,timestamptz,text,text) to authenticated;
grant execute on function public.accept_business_recommendation_invitation(text,uuid) to authenticated;
grant execute on function public.respond_to_business_recommendation(uuid,text,text,text,boolean) to authenticated;
grant execute on function public.collect_business_recommendation(uuid) to authenticated;
grant execute on function public.revoke_business_recommendation(uuid,text) to authenticated;
grant execute on function public.create_business_capability_profile_share(uuid,text,timestamptz) to authenticated;
grant execute on function public.read_business_capability_profile_share(text) to anon,authenticated;
grant execute on function public.revoke_business_capability_profile_share(uuid) to authenticated;

insert into storage.buckets(id,name,public,allowed_mime_types)
values('business-recommendations','business-recommendations',false,array['application/pdf'])
on conflict(id) do update set public=false,allowed_mime_types=excluded.allowed_mime_types;

create function public.can_read_business_recommendation_document(p_object_name text)
returns boolean language plpgsql stable security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid(); v_recommendation_id uuid;
begin
  if v_actor is null or p_object_name is null
    or split_part(p_object_name,'/',1)<>'recommendations'
    or split_part(p_object_name,'/',2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' then
    return false;
  end if;
  v_recommendation_id:=split_part(p_object_name,'/',2)::uuid;
  return exists(select 1 from public.business_recommendations r
    where r.id=v_recommendation_id and (
      (r.status='pending' and exists(select 1 from public.businesses b where b.id=r.recommender_business_id
        and (b.owner_id=v_actor or exists(select 1 from public.business_members bm
          where bm.business_id=b.id and bm.user_id=v_actor and bm.role in ('owner','admin')))))
      or (r.status='approved' and (
        exists(select 1 from public.businesses b where b.id=r.beneficiary_business_id
          and (b.owner_id=v_actor or exists(select 1 from public.business_members bm
            where bm.business_id=b.id and bm.user_id=v_actor and bm.role in ('owner','admin','operator'))))
        or exists(select 1 from public.businesses b where b.id=r.recommender_business_id
          and (b.owner_id=v_actor or exists(select 1 from public.business_members bm
            where bm.business_id=b.id and bm.user_id=v_actor and bm.role in ('owner','admin','operator'))))
      ))
    ));
end;
$$;

create function public.can_upload_business_recommendation_document(p_object_name text)
returns boolean language plpgsql stable security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid(); v_recommendation_id uuid;
begin
  if v_actor is null or p_object_name is null
    or split_part(p_object_name,'/',1)<>'recommendations'
    or split_part(p_object_name,'/',2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' then
    return false;
  end if;
  v_recommendation_id:=split_part(p_object_name,'/',2)::uuid;
  return exists(select 1 from public.business_recommendations r
    join public.businesses b on b.id=r.recommender_business_id
    where r.id=v_recommendation_id and r.status='pending'
      and (b.owner_id=v_actor or exists(select 1 from public.business_members bm
        where bm.business_id=b.id and bm.user_id=v_actor and bm.role in ('owner','admin'))));
end;
$$;
revoke all on function public.can_read_business_recommendation_document(text) from public,anon;
revoke all on function public.can_upload_business_recommendation_document(text) from public,anon;
grant execute on function public.can_read_business_recommendation_document(text) to authenticated;
grant execute on function public.can_upload_business_recommendation_document(text) to authenticated;

create policy business_recommendation_documents_party_read on storage.objects
for select to authenticated using (
  bucket_id='business-recommendations' and public.can_read_business_recommendation_document(name)
);
create policy business_recommendation_documents_recommender_upload on storage.objects
for insert to authenticated with check (
  bucket_id='business-recommendations' and public.can_upload_business_recommendation_document(name)
);

create policy business_recommendation_documents_no_update on storage.objects
for update to authenticated using(false) with check(false);
create policy business_recommendation_documents_no_delete on storage.objects
for delete to authenticated using(false);

      or p_invitation_token_hash is null or p_invitation_token_hash !~ '^[0-9a-f]{64}$'
      or p_invitation_expires_at is null or p_invitation_expires_at<=now() then
      raise exception 'INVALID_EXTERNAL_INVITATION' using errcode='22023';
    end if;
  elsif p_invited_email is not null or p_invitation_token_hash is not null or p_invitation_expires_at is not null then
    raise exception 'INVALID_RECOMMENDER_TARGET' using errcode='22023';
  elsif not exists(select 1 from public.businesses b where b.id=p_recommender_business_id and b.archived_at is null) then
    raise exception 'RECOMMENDER_NOT_FOUND' using errcode='P0002';
  end if;
  v_target:=coalesce(p_recommender_business_id::text,lower(btrim(p_invited_email)));
  perform pg_advisory_xact_lock(hashtextextended(p_beneficiary_business_id::text||':'||v_target,0));
  if p_recommender_business_id is not null then
    select r.id into v_id from public.business_recommendations r
      where r.beneficiary_business_id=p_beneficiary_business_id
        and r.recommender_business_id=p_recommender_business_id limit 1;
  else
    select r.id into v_id from public.business_recommendations r
      where r.beneficiary_business_id=p_beneficiary_business_id
        and r.recommender_business_id is null and lower(r.invited_email)=lower(btrim(p_invited_email)) limit 1;
  end if;
  if v_id is not null then return v_id; end if;
  if char_length(btrim(coalesce(p_relationship_description,''))) not between 8 and 1000 then
    raise exception 'INVALID_RELATIONSHIP_DESCRIPTION' using errcode='22023';
  end if;
  if p_proposed_text is not null and char_length(p_proposed_text)>12000 then
    raise exception 'PROPOSED_TEXT_TOO_LONG' using errcode='22023';
  end if;
  insert into public.business_recommendations(beneficiary_business_id,recommender_business_id,invited_email,
    invitation_token_hash,invitation_expires_at,relationship_description,proposed_text,created_by)
  values(p_beneficiary_business_id,p_recommender_business_id,lower(nullif(btrim(p_invited_email),'')),
    p_invitation_token_hash,p_invitation_expires_at,btrim(p_relationship_description),nullif(btrim(p_proposed_text),''),v_actor)
  returning id into v_id;
  insert into public.business_recommendation_events(recommendation_id,event_type,actor_user_id)
    values(v_id,'requested',v_actor);
  return v_id;
end;
$$;

create function public.accept_business_recommendation_invitation(p_token_hash text,p_recommender_business_id uuid)
returns uuid language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid(); v_id uuid; v_email text:=lower(coalesce(auth.jwt()->>'email',''));
begin
  if v_actor is null or p_token_hash is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
  if not exists(select 1 from public.businesses b where b.id=p_recommender_business_id and b.archived_at is null
    and (b.owner_id=v_actor or exists(select 1 from public.business_members bm where bm.business_id=b.id
      and bm.user_id=v_actor and bm.role in ('owner','admin')))) then
    raise exception 'RECOMMENDER_BUSINESS_ACCESS_REQUIRED' using errcode='42501';
  end if;
  update public.business_recommendations r set recommender_business_id=p_recommender_business_id,
    invited_email=null,invitation_token_hash=null,invitation_expires_at=null,updated_at=now()
  where r.invitation_token_hash=p_token_hash and r.status='pending' and r.invitation_expires_at>now()
    and r.invited_email=v_email
    and not exists(select 1 from public.business_recommendations x
      where x.beneficiary_business_id=r.beneficiary_business_id and x.recommender_business_id=p_recommender_business_id)
  returning r.id into v_id;
  if v_id is null then raise exception 'INVITATION_INVALID_OR_EXPIRED' using errcode='22023'; end if;
  insert into public.business_recommendation_events(recommendation_id,event_type,actor_user_id)
    values(v_id,'invitation_accepted',v_actor);
  return v_id;
end;
$$;

create function public.respond_to_business_recommendation(
  p_recommendation_id uuid,p_decision text,p_approved_text text,p_document_path text,
  p_share_in_capability_profile boolean default false
) returns integer language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid(); v_recommender uuid; v_version integer;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
  if p_decision is null or p_decision not in ('approve_text','upload_document','decline') then
    raise exception 'INVALID_RECOMMENDATION_DECISION' using errcode='22023';
  end if;
  select recommender_business_id into v_recommender from public.business_recommendations
    where id=p_recommendation_id and status='pending' for update;
  if v_recommender is null or not exists(select 1 from public.businesses b where b.id=v_recommender
    and (b.owner_id=v_actor or exists(select 1 from public.business_members bm where bm.business_id=b.id
      and bm.user_id=v_actor and bm.role in ('owner','admin')))) then
    raise exception 'RECOMMENDER_APPROVAL_ACCESS_REQUIRED' using errcode='42501';
  end if;
  if p_decision='decline' then
    update public.business_recommendations set status='declined',updated_at=now() where id=p_recommendation_id;
    insert into public.business_recommendation_events(recommendation_id,event_type,actor_user_id)
      values(p_recommendation_id,'declined',v_actor);
    return 0;
  end if;
  if p_decision='approve_text' and char_length(btrim(coalesce(p_approved_text,'')))<30 then
    raise exception 'APPROVED_TEXT_REQUIRED' using errcode='22023';
  end if;
  if p_decision='upload_document' and (p_document_path is null
    or p_document_path not like 'recommendations/%'
    or split_part(p_document_path,'/',2)<>p_recommendation_id::text
    or not exists(select 1 from storage.objects o where o.bucket_id='business-recommendations' and o.name=p_document_path)) then
    raise exception 'PRIVATE_RECOMMENDATION_DOCUMENT_REQUIRED' using errcode='22023';
  end if;
  if (p_decision='approve_text' and p_document_path is not null)
    or (p_decision='upload_document' and p_approved_text is not null) then
    raise exception 'AMBIGUOUS_RECOMMENDATION_CONTENT' using errcode='22023';
  end if;
  update public.business_recommendations set status='approved',
    approved_text=case when p_decision='approve_text' then btrim(p_approved_text) else null end,
    approved_document_path=case when p_decision='upload_document' then p_document_path else null end,
    share_in_capability_profile=case when p_decision='approve_text' then coalesce(p_share_in_capability_profile,false) else false end,
    approved_by=v_actor,approved_at=now(),approved_version=approved_version+1,updated_at=now()
  where id=p_recommendation_id returning approved_version into v_version;
  insert into public.business_recommendation_events(recommendation_id,event_type,actor_user_id,version)
    values(p_recommendation_id,case when p_decision='approve_text' then 'approved_text' else 'document_uploaded' end,v_actor,v_version);
  return v_version;
end;
$$;

create function public.collect_business_recommendation(p_recommendation_id uuid)
returns table(approved_text text,approved_document_path text,approved_version integer)
language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid(); v_version integer;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
  return query update public.business_recommendations r set updated_at=now()
    where r.id=p_recommendation_id and r.status='approved'
      and exists(select 1 from public.businesses b where b.id=r.beneficiary_business_id
        and (b.owner_id=v_actor or exists(select 1 from public.business_members bm where bm.business_id=b.id
          and bm.user_id=v_actor and bm.role in ('owner','admin','operator'))))
    returning r.approved_text,r.approved_document_path,r.approved_version;
  if not found then raise exception 'APPROVED_RECOMMENDATION_NOT_AVAILABLE' using errcode='42501'; end if;
  select r.approved_version into v_version from public.business_recommendations r where r.id=p_recommendation_id;
  insert into public.business_recommendation_events(recommendation_id,event_type,actor_user_id,version)
    values(p_recommendation_id,'collected',v_actor,v_version);
end;
$$;

create function public.revoke_business_recommendation(p_recommendation_id uuid,p_reason text)
returns void language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid();
begin
  if v_actor is null or char_length(btrim(coalesce(p_reason,''))) not between 8 and 500 then
    raise exception 'INVALID_REVOCATION' using errcode='22023';
  end if;
  update public.business_recommendations r set status='revoked',updated_at=now()
    where r.id=p_recommendation_id and r.status='approved'
      and exists(select 1 from public.businesses b where b.id=r.recommender_business_id
        and (b.owner_id=v_actor or exists(select 1 from public.business_members bm where bm.business_id=b.id
          and bm.user_id=v_actor and bm.role in ('owner','admin'))));
  if not found then raise exception 'RECOMMENDER_REVOCATION_ACCESS_REQUIRED' using errcode='42501'; end if;
  insert into public.business_recommendation_events(recommendation_id,event_type,actor_user_id,details)
    values(p_recommendation_id,'revoked',v_actor,jsonb_build_object('reason',btrim(p_reason)));
end;
$$;

create function public.create_business_capability_profile_share(
  p_business_id uuid,p_token_hash text,p_expires_at timestamptz
) returns uuid language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid(); v_id uuid; v_snapshot jsonb;
begin
  if v_actor is null or not exists(select 1 from public.businesses b where b.id=p_business_id
    and b.archived_at is null and b.is_public=true
    and (b.owner_id=v_actor or exists(select 1 from public.business_members bm
      where bm.business_id=b.id and bm.user_id=v_actor and bm.role in ('owner','admin','operator')))
    and exists(select 1 from public.business_special_tags t where t.business_id=b.id
      and t.tag_key='certified' and t.status='active')) then
    raise exception 'CERTIFIED_PUBLIC_BUSINESS_REQUIRED' using errcode='42501';
  end if;
  if p_token_hash is null or p_token_hash !~ '^[0-9a-f]{64}$'
    or (p_expires_at is not null and p_expires_at<=now()) then
    raise exception 'INVALID_CAPABILITY_PROFILE_SHARE' using errcode='22023';
  end if;

  select jsonb_build_object(
    'business_name',b.name,
    'description',b.description,
    'category',bc.name,
    'location',b.location,
    'contacts',jsonb_build_object('phone',b.phone,'email',b.email,'website',b.website),
    'trust_statuses',coalesce((
      select jsonb_agg(t.tag_key order by t.tag_key) from public.business_special_tags t
      where t.business_id=b.id and t.status='active'
        and t.tag_key in ('partner','sponsor','verified','certified')
    ),'[]'::jsonb),
    'recommendations',coalesce((
      select jsonb_agg(jsonb_build_object(
        'issuer',rb.name,'text',r.approved_text,'version',r.approved_version
      ) order by r.created_at desc)
      from public.business_recommendations r
      join public.businesses rb on rb.id=r.recommender_business_id
      where r.beneficiary_business_id=b.id and r.status='approved'
        and r.share_in_capability_profile=true and r.approved_text is not null
    ),'[]'::jsonb),
    'updated_at',now(),
    'public_url','/empresas/'||b.slug,
    'logo_url',b.logo_url,
    'cover_url',b.cover_url
  ) into v_snapshot
  from public.businesses b
  left join public.business_categories bc on bc.id=b.category_id
  where b.id=p_business_id;

  if v_snapshot is null or v_snapshot::text ~* '"owner"' then
    raise exception 'INVALID_CAPABILITY_PROFILE_SNAPSHOT' using errcode='22023';
  end if;
  insert into public.business_capability_profile_shares(business_id,token_hash,snapshot,created_by,expires_at)
    values(p_business_id,p_token_hash,v_snapshot,v_actor,p_expires_at) returning id into v_id;
  insert into public.business_capability_profile_share_events(share_id,event_type,actor_user_id)
    values(v_id,'created',v_actor);
  return v_id;
end;
$$;

create function public.read_business_capability_profile_share(p_token_hash text)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $$
declare v_snapshot jsonb; v_share_id uuid; v_business_id uuid;
begin
  select s.id,s.business_id,s.snapshot into v_share_id,v_business_id,v_snapshot
  from public.business_capability_profile_shares s
  join public.businesses b on b.id=s.business_id
  where s.token_hash=p_token_hash and s.revoked_at is null
    and (s.expires_at is null or s.expires_at>now()) and b.is_public=true and b.archived_at is null
    and exists(select 1 from public.business_special_tags t where t.business_id=b.id
      and t.tag_key='certified' and t.status='active') limit 1;
  if v_share_id is null then return null; end if;

  -- Trust states and recommendations are refreshed at read time so revocations
  -- by the issuing business are effective on every previously shared link.
  v_snapshot := v_snapshot || jsonb_build_object(
    'trust_statuses',coalesce((
      select jsonb_agg(t.tag_key order by t.tag_key) from public.business_special_tags t
      where t.business_id=v_business_id and t.status='active'
        and t.tag_key in ('partner','sponsor','verified','certified')
    ),'[]'::jsonb),
    'recommendations',coalesce((
      select jsonb_agg(jsonb_build_object(
        'issuer',rb.name,'text',r.approved_text,'version',r.approved_version
      ) order by r.created_at desc)
      from public.business_recommendations r
      join public.businesses rb on rb.id=r.recommender_business_id
      where r.beneficiary_business_id=v_business_id and r.status='approved'
        and r.share_in_capability_profile=true and r.approved_text is not null
    ),'[]'::jsonb)
  );
  insert into public.business_capability_profile_share_events(share_id,event_type)
    values(v_share_id,'accessed');
  return v_snapshot;
end;
$$;

create function public.revoke_business_capability_profile_share(p_share_id uuid)
returns void language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid();
begin
  update public.business_capability_profile_shares s set revoked_at=now()
    where s.id=p_share_id and s.revoked_at is null and exists(select 1 from public.businesses b
      where b.id=s.business_id and (b.owner_id=v_actor or exists(select 1 from public.business_members bm
        where bm.business_id=b.id and bm.user_id=v_actor and bm.role in ('owner','admin','operator'))));
  if not found then raise exception 'PROFILE_SHARE_NOT_FOUND_OR_FORBIDDEN' using errcode='42501'; end if;
  insert into public.business_capability_profile_share_events(share_id,event_type,actor_user_id)
    values(p_share_id,'revoked',v_actor);
end;
$$;

revoke all on function public.create_business_recommendation_request(uuid,uuid,text,text,timestamptz,text,text) from public,anon;
revoke all on function public.accept_business_recommendation_invitation(text,uuid) from public,anon;
revoke all on function public.respond_to_business_recommendation(uuid,text,text,text,boolean) from public,anon;
revoke all on function public.collect_business_recommendation(uuid) from public,anon;
revoke all on function public.revoke_business_recommendation(uuid,text) from public,anon;
revoke all on function public.create_business_capability_profile_share(uuid,text,timestamptz) from public,anon;
revoke all on function public.read_business_capability_profile_share(text) from public,anon;
revoke all on function public.revoke_business_capability_profile_share(uuid) from public,anon;
grant execute on function public.create_business_recommendation_request(uuid,uuid,text,text,timestamptz,text,text) to authenticated;
grant execute on function public.accept_business_recommendation_invitation(text,uuid) to authenticated;
grant execute on function public.respond_to_business_recommendation(uuid,text,text,text,boolean) to authenticated;
grant execute on function public.collect_business_recommendation(uuid) to authenticated;
grant execute on function public.revoke_business_recommendation(uuid,text) to authenticated;
grant execute on function public.create_business_capability_profile_share(uuid,text,timestamptz) to authenticated;
grant execute on function public.read_business_capability_profile_share(text) to anon,authenticated;
grant execute on function public.revoke_business_capability_profile_share(uuid) to authenticated;

insert into storage.buckets(id,name,public,allowed_mime_types)
values('business-recommendations','business-recommendations',false,array['application/pdf'])
on conflict(id) do update set public=false,allowed_mime_types=excluded.allowed_mime_types;

create function public.can_read_business_recommendation_document(p_object_name text)
returns boolean language plpgsql stable security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid(); v_recommendation_id uuid;
begin
  if v_actor is null or p_object_name is null
    or split_part(p_object_name,'/',1)<>'recommendations'
    or split_part(p_object_name,'/',2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' then
    return false;
  end if;
  v_recommendation_id:=split_part(p_object_name,'/',2)::uuid;
  return exists(select 1 from public.business_recommendations r
    where r.id=v_recommendation_id and (
      (r.status='pending' and exists(select 1 from public.businesses b where b.id=r.recommender_business_id
        and (b.owner_id=v_actor or exists(select 1 from public.business_members bm
          where bm.business_id=b.id and bm.user_id=v_actor and bm.role in ('owner','admin')))))
      or (r.status='approved' and (
        exists(select 1 from public.businesses b where b.id=r.beneficiary_business_id
          and (b.owner_id=v_actor or exists(select 1 from public.business_members bm
            where bm.business_id=b.id and bm.user_id=v_actor and bm.role in ('owner','admin','operator'))))
        or exists(select 1 from public.businesses b where b.id=r.recommender_business_id
          and (b.owner_id=v_actor or exists(select 1 from public.business_members bm
            where bm.business_id=b.id and bm.user_id=v_actor and bm.role in ('owner','admin','operator'))))
      ))
    ));
end;
$$;

create function public.can_upload_business_recommendation_document(p_object_name text)
returns boolean language plpgsql stable security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid(); v_recommendation_id uuid;
begin
  if v_actor is null or p_object_name is null
    or split_part(p_object_name,'/',1)<>'recommendations'
    or split_part(p_object_name,'/',2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' then
    return false;
  end if;
  v_recommendation_id:=split_part(p_object_name,'/',2)::uuid;
  return exists(select 1 from public.business_recommendations r
    join public.businesses b on b.id=r.recommender_business_id
    where r.id=v_recommendation_id and r.status='pending'
      and (b.owner_id=v_actor or exists(select 1 from public.business_members bm
        where bm.business_id=b.id and bm.user_id=v_actor and bm.role in ('owner','admin'))));
end;
$$;
revoke all on function public.can_read_business_recommendation_document(text) from public,anon;
revoke all on function public.can_upload_business_recommendation_document(text) from public,anon;
grant execute on function public.can_read_business_recommendation_document(text) to authenticated;
grant execute on function public.can_upload_business_recommendation_document(text) to authenticated;

create policy business_recommendation_documents_party_read on storage.objects
for select to authenticated using (
  bucket_id='business-recommendations' and public.can_read_business_recommendation_document(name)
);
create policy business_recommendation_documents_recommender_upload on storage.objects
for insert to authenticated with check (
  bucket_id='business-recommendations' and public.can_upload_business_recommendation_document(name)
);

create policy business_recommendation_documents_no_update on storage.objects
for update to authenticated using(false) with check(false);
create policy business_recommendation_documents_no_delete on storage.objects
for delete to authenticated using(false);
