-- F3.77: embedded professional network and private relationship management.
create table if not exists public.professional_profiles (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  headline text,
  about text,
  skills text[] not null default '{}',
  experience_summary text,
  business_id uuid references public.businesses(id) on delete set null,
  visibility text not null default 'PUBLIC' check (visibility in ('PUBLIC','NETWORK','PRIVATE')),
  allow_connection_requests boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint professional_profile_headline_length check (headline is null or length(headline)<=160),
  constraint professional_profile_about_length check (about is null or length(about)<=2000),
  constraint professional_profile_experience_length check (experience_summary is null or length(experience_summary)<=2000),
  constraint professional_profile_skills_count check (cardinality(skills)<=20)
);
create index if not exists professional_profiles_business_idx on public.professional_profiles(business_id) where business_id is not null;
create index if not exists professional_profiles_visibility_updated_idx on public.professional_profiles(visibility,updated_at desc);

create table if not exists public.professional_connections (
  id uuid primary key default gen_random_uuid(),
  requester_id uuid not null references public.profiles(id) on delete cascade,
  recipient_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'PENDING' check (status in ('PENDING','ACCEPTED','DECLINED','CANCELLED')),
  message text,
  responded_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint professional_connection_distinct_users check (requester_id<>recipient_id),
  constraint professional_connection_message_length check (message is null or length(message)<=500)
);
create unique index if not exists professional_connections_pair_unique
  on public.professional_connections(least(requester_id,recipient_id),greatest(requester_id,recipient_id))
  where status in ('PENDING','ACCEPTED');
create index if not exists professional_connections_recipient_status_idx
  on public.professional_connections(recipient_id,status,created_at desc);
create index if not exists professional_connections_requester_status_idx
  on public.professional_connections(requester_id,status,created_at desc);

create table if not exists public.professional_contact_notes (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  contact_user_id uuid not null references public.profiles(id) on delete cascade,
  note text not null check (length(trim(note)) between 1 and 2000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint professional_contact_note_distinct_users check (owner_id<>contact_user_id),
  unique(owner_id,contact_user_id)
);
create index if not exists professional_contact_notes_owner_updated_idx
  on public.professional_contact_notes(owner_id,updated_at desc);

alter table public.professional_profiles enable row level security;
alter table public.professional_connections enable row level security;
alter table public.professional_contact_notes enable row level security;

revoke all on public.professional_profiles,public.professional_connections,public.professional_contact_notes from public,anon;
grant select,insert,update on public.professional_profiles to authenticated;
grant select,insert,update on public.professional_connections to authenticated;
grant select,insert,update,delete on public.professional_contact_notes to authenticated;

drop policy if exists professional_profiles_read on public.professional_profiles;
create policy professional_profiles_read on public.professional_profiles for select to authenticated
using (
  user_id=auth.uid()
  or (visibility='PUBLIC' and exists(select 1 from public.profiles p where p.id=user_id and p.account_status='ACTIVE'))
  or (visibility='NETWORK' and exists(
    select 1 from public.professional_connections c
    where c.status='ACCEPTED'
      and ((c.requester_id=auth.uid() and c.recipient_id=user_id)
        or (c.recipient_id=auth.uid() and c.requester_id=user_id))
  ))
);
drop policy if exists professional_profiles_insert_own on public.professional_profiles;
create policy professional_profiles_insert_own on public.professional_profiles for insert to authenticated
with check (user_id=auth.uid() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.account_status='ACTIVE'));
drop policy if exists professional_profiles_update_own on public.professional_profiles;
create policy professional_profiles_update_own on public.professional_profiles for update to authenticated
using (user_id=auth.uid())
with check (user_id=auth.uid() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.account_status='ACTIVE'));

drop policy if exists professional_connections_read_participant on public.professional_connections;
create policy professional_connections_read_participant on public.professional_connections for select to authenticated
using (requester_id=auth.uid() or recipient_id=auth.uid());
drop policy if exists professional_connections_request on public.professional_connections;
create policy professional_connections_request on public.professional_connections for insert to authenticated
with check (
  requester_id=auth.uid() and status='PENDING'
  and exists(select 1 from public.profiles p where p.id=recipient_id and p.account_status='ACTIVE')
  and exists(select 1 from public.professional_profiles pp where pp.user_id=recipient_id and pp.allow_connection_requests=true and pp.visibility<>'PRIVATE')
);
drop policy if exists professional_connections_respond on public.professional_connections;
create policy professional_connections_respond on public.professional_connections for update to authenticated
using (recipient_id=auth.uid() and status='PENDING')
with check (recipient_id=auth.uid() and status in ('ACCEPTED','DECLINED') and responded_at is not null);
drop policy if exists professional_connections_cancel on public.professional_connections;
create policy professional_connections_cancel on public.professional_connections for update to authenticated
using (requester_id=auth.uid() and status='PENDING')
with check (requester_id=auth.uid() and status='CANCELLED');

drop policy if exists professional_contact_notes_owner on public.professional_contact_notes;
create policy professional_contact_notes_owner on public.professional_contact_notes for all to authenticated
using (owner_id=auth.uid() and exists(
  select 1 from public.professional_connections c
  where c.status='ACCEPTED' and (
    (c.requester_id=auth.uid() and c.recipient_id=contact_user_id)
    or (c.recipient_id=auth.uid() and c.requester_id=contact_user_id)
  )
))
with check (owner_id=auth.uid() and exists(
  select 1 from public.professional_connections c
  where c.status='ACCEPTED' and (
    (c.requester_id=auth.uid() and c.recipient_id=contact_user_id)
    or (c.recipient_id=auth.uid() and c.requester_id=contact_user_id)
  )
));

create or replace function public.guard_professional_profile_business()
returns trigger language plpgsql security invoker set search_path=pg_catalog,public,auth,pg_temp as $$
begin
  if new.business_id is not null and not exists(
    select 1 from public.business_members bm
    where bm.business_id=new.business_id and bm.user_id=new.user_id
  ) and not exists(
    select 1 from public.businesses b where b.id=new.business_id and b.owner_id=new.user_id
  ) then
    raise exception 'PROFESSIONAL_BUSINESS_MEMBERSHIP_REQUIRED' using errcode='42501';
  end if;
  new.updated_at:=now();
  return new;
end $$;
revoke all on function public.guard_professional_profile_business() from public,anon,authenticated;
drop trigger if exists professional_profile_business_guard on public.professional_profiles;
create trigger professional_profile_business_guard before insert or update on public.professional_profiles
for each row execute function public.guard_professional_profile_business();

create or replace function public.search_professional_network_f377(p_query text default null,p_limit integer default 30)
returns table(
  user_id uuid,full_name text,location text,bio text,headline text,about text,
  skills text[],experience_summary text,business_id uuid,business_name text,
  visibility text,connection_status text,connection_id uuid
)
language plpgsql
security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare v_actor uuid:=auth.uid(); v_query text:=nullif(trim(coalesce(p_query,'')),'');
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.account_status='ACTIVE') then
    raise exception 'AUTHENTICATED_ACTIVE_ACCOUNT_REQUIRED' using errcode='42501';
  end if;
  return query
  select p.id,p.full_name,p.location,p.bio,pp.headline,pp.about,pp.skills,pp.experience_summary,
    pp.business_id,b.name,pp.visibility,c.status,c.id
  from public.professional_profiles pp
  join public.profiles p on p.id=pp.user_id and p.account_status='ACTIVE'
  left join public.businesses b on b.id=pp.business_id and b.is_public=true and b.archived_at is null
  left join lateral (
    select pc.status,pc.id
    from public.professional_connections pc
    where (pc.requester_id=v_actor and pc.recipient_id=p.id)
       or (pc.recipient_id=v_actor and pc.requester_id=p.id)
    order by pc.created_at desc limit 1
  ) c on true
  where p.id<>v_actor
    and (pp.visibility='PUBLIC' or (pp.visibility='NETWORK' and c.status='ACCEPTED'))
    and (v_query is null or
      coalesce(p.full_name,'') ilike '%'||v_query||'%'
      or coalesce(pp.headline,'') ilike '%'||v_query||'%'
      or coalesce(pp.about,'') ilike '%'||v_query||'%'
      or coalesce(b.name,'') ilike '%'||v_query||'%'
      or exists(select 1 from unnest(pp.skills) s where s ilike '%'||v_query||'%'))
  order by case when c.status='ACCEPTED' then 0 else 1 end,pp.updated_at desc
  limit least(greatest(coalesce(p_limit,30),1),50);
end;
$$;
revoke all on function public.search_professional_network_f377(text,integer) from public,anon;
grant execute on function public.search_professional_network_f377(text,integer) to authenticated;

create or replace function public.request_professional_connection_f377(p_recipient_id uuid,p_message text default null)
returns uuid
language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp as $$
declare v_actor uuid:=auth.uid(); v_id uuid;
begin
  if v_actor is null or p_recipient_id is null or p_recipient_id=v_actor
    or length(coalesce(p_message,''))>500 then
    raise exception 'INVALID_CONNECTION_REQUEST' using errcode='22023';
  end if;
  if not exists(select 1 from public.profiles where id=v_actor and account_status='ACTIVE')
    or not exists(select 1 from public.profiles where id=p_recipient_id and account_status='ACTIVE')
    or not exists(select 1 from public.professional_profiles where user_id=p_recipient_id and visibility<>'PRIVATE' and allow_connection_requests=true) then
    raise exception 'CONNECTION_TARGET_UNAVAILABLE' using errcode='42501';
  end if;
  insert into public.professional_connections(requester_id,recipient_id,message,status)
  values(v_actor,p_recipient_id,nullif(trim(coalesce(p_message,'')),''),'PENDING')
  returning id into v_id;
  insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
  values(p_recipient_id,'PROFESSIONAL_CONNECTION_REQUEST','Novo pedido de ligação profissional',
    'Um profissional pretende estabelecer contacto consigo.','PROFESSIONAL_CONNECTION',v_id);
  return v_id;
end;
$$;
revoke all on function public.request_professional_connection_f377(uuid,text) from public,anon;
grant execute on function public.request_professional_connection_f377(uuid,text) to authenticated;


-- Connection participants and request content are immutable after creation.
create or replace function public.guard_professional_connection_update_f377()
returns trigger language plpgsql set search_path=pg_catalog,public,auth,pg_temp as $$
begin
  if new.requester_id is distinct from old.requester_id
    or new.recipient_id is distinct from old.recipient_id
    or new.message is distinct from old.message
    or new.created_at is distinct from old.created_at then
    raise exception 'PROFESSIONAL_CONNECTION_IDENTITY_IMMUTABLE' using errcode='23514';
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
drop trigger if exists professional_connection_update_guard on public.professional_connections;
create trigger professional_connection_update_guard before update on public.professional_connections
for each row execute function public.guard_professional_connection_update_f377();

create or replace function public.notify_professional_connection_accepted_f377()
returns trigger language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp as $$
begin
  if old.status='PENDING' and new.status='ACCEPTED' then
    insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
    values(new.requester_id,'PROFESSIONAL_CONNECTION_ACCEPTED','Pedido de ligação aceite',
      'O seu pedido de ligação profissional foi aceite.','PROFESSIONAL_CONNECTION',new.id);
  end if;
  return new;
end $$;
revoke all on function public.notify_professional_connection_accepted_f377() from public,anon,authenticated;
drop trigger if exists professional_connection_accepted_notification on public.professional_connections;
create trigger professional_connection_accepted_notification after update on public.professional_connections
for each row execute function public.notify_professional_connection_accepted_f377();


-- A participant may see the limited identity of people with whom a connection request or accepted relation exists,
-- even when the other person's professional profile is set to private.
create or replace function public.professional_connection_directory_f377(p_user_ids uuid[])
returns table(user_id uuid,full_name text,location text,headline text,business_name text)
language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp as $$
declare v_actor uuid:=auth.uid();
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.account_status='ACTIVE') then
    raise exception 'AUTHENTICATED_ACTIVE_ACCOUNT_REQUIRED' using errcode='42501';
  end if;
  if coalesce(cardinality(p_user_ids),0)>100 then
    raise exception 'TOO_MANY_CONNECTION_IDENTITIES' using errcode='22023';
  end if;
  return query
  select p.id,p.full_name,p.location,pp.headline,
    case when b.is_public=true and b.archived_at is null then b.name else null end
  from public.profiles p
  left join public.professional_profiles pp on pp.user_id=p.id
  left join public.businesses b on b.id=pp.business_id
  where p.id=any(coalesce(p_user_ids,'{}'::uuid[]))
    and p.account_status='ACTIVE'
    and exists(
      select 1 from public.professional_connections c
      where c.status in ('PENDING','ACCEPTED')
        and ((c.requester_id=v_actor and c.recipient_id=p.id)
          or (c.recipient_id=v_actor and c.requester_id=p.id))
    );
end;
$$;
revoke all on function public.professional_connection_directory_f377(uuid[]) from public,anon;
grant execute on function public.professional_connection_directory_f377(uuid[]) to authenticated;
