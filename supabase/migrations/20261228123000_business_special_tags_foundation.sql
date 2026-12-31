-- Special business classifications are independent of economic-sector categories.
-- Public readers can only see active non-owner tags. All mutations go through the
-- audited Super Admin RPC below; no paid checkout path is modified here.

create table if not exists public.business_special_tags (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete restrict,
  tag_key text not null check (tag_key in ('partner','sponsor','owner','verified','certified')),
  status text not null default 'active' check (status in ('active','suspended','revoked')),
  reason text not null check (char_length(btrim(reason)) between 8 and 500),
  created_by uuid not null references auth.users(id),
  updated_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  -- Null means no expiry. An expired tag counts as inactive everywhere.
  expires_at timestamptz,
  unique (business_id, tag_key)
);

create index if not exists business_special_tags_tag_status_idx
  on public.business_special_tags (tag_key, status, business_id);

create table if not exists public.business_special_tag_events (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete restrict,
  tag_id uuid references public.business_special_tags(id) on delete set null,
  tag_key text not null check (tag_key in ('partner','sponsor','owner','verified','certified')),
  previous_status text check (previous_status in ('active','suspended','revoked')),
  new_status text not null check (new_status in ('active','suspended','revoked')),
  reason text not null check (char_length(btrim(reason)) between 8 and 500),
  actor_user_id uuid not null references auth.users(id),
  occurred_at timestamptz not null default now()
);

create index if not exists business_special_tag_events_business_time_idx
  on public.business_special_tag_events (business_id, occurred_at desc);

alter table public.business_special_tags enable row level security;
alter table public.business_special_tag_events enable row level security;

drop policy if exists business_special_tags_public_read on public.business_special_tags;
create policy business_special_tags_public_read
  on public.business_special_tags for select to anon, authenticated
  using (
    status = 'active'
    and (expires_at is null or expires_at > now())
    and tag_key <> 'owner'
    and exists (
      select 1 from public.businesses b
      where b.id = business_special_tags.business_id
        and b.is_public = true
        and b.archived_at is null
    )
  );

drop policy if exists business_special_tags_super_admin_read on public.business_special_tags;
create policy business_special_tags_super_admin_read
  on public.business_special_tags for select to authenticated
  using (
    exists (
      select 1 from public.platform_members pm
      where pm.user_id = (select auth.uid())
        and pm.active = true
        and pm.role = 'super_admin'
    )
  );

drop policy if exists business_special_tag_events_super_admin_read on public.business_special_tag_events;
create policy business_special_tag_events_super_admin_read
  on public.business_special_tag_events for select to authenticated
  using (
    exists (
      select 1 from public.platform_members pm
      where pm.user_id = (select auth.uid())
        and pm.active = true
        and pm.role = 'super_admin'
    )
  );

revoke all on public.business_special_tags from anon, authenticated;
-- The justification and the staff member behind a tag stay in the back-office history.
grant select (id, business_id, tag_key, status, expires_at, updated_at)
  on public.business_special_tags to anon, authenticated;
revoke all on public.business_special_tag_events from anon, authenticated;
grant select on public.business_special_tag_events to authenticated;

create or replace function public.admin_set_business_special_tag(
  p_business_id uuid,
  p_tag_key text,
  p_status text,
  p_reason text
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_actor uuid := auth.uid();
  v_tag_id uuid;
  v_previous text;
begin
  if v_actor is null or not exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  ) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;

  if p_tag_key is null or p_tag_key not in ('partner','sponsor','owner','verified','certified')
     or p_status is null or p_status not in ('active','suspended','revoked')
     or p_reason is null or char_length(btrim(p_reason)) not between 8 and 500 then
    raise exception 'INVALID_SPECIAL_TAG_INPUT' using errcode = '22023';
  end if;

  if not exists (
    select 1 from public.businesses b
    where b.id = p_business_id and b.archived_at is null
  ) then
    raise exception 'BUSINESS_NOT_FOUND' using errcode = 'P0002';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(p_business_id::text || ':' || p_tag_key, 0));

  select t.id, t.status into v_tag_id, v_previous
  from public.business_special_tags t
  where t.business_id = p_business_id and t.tag_key = p_tag_key
  for update;

  if v_tag_id is null then
    insert into public.business_special_tags
      (business_id, tag_key, status, reason, created_by, updated_by)
    values
      (p_business_id, p_tag_key, p_status, btrim(p_reason), v_actor, v_actor)
    returning id into v_tag_id;
  else
    update public.business_special_tags
    set status = p_status,
        reason = btrim(p_reason),
        updated_by = v_actor,
        updated_at = now()
    where id = v_tag_id;
  end if;

  insert into public.business_special_tag_events
    (business_id, tag_id, tag_key, previous_status, new_status, reason, actor_user_id)
  values
    (p_business_id, v_tag_id, p_tag_key, v_previous, p_status, btrim(p_reason), v_actor);

  return v_tag_id;
end;
$$;

revoke all on function public.admin_set_business_special_tag(uuid,text,text,text) from public, anon;
grant execute on function public.admin_set_business_special_tag(uuid,text,text,text) to authenticated;

comment on table public.business_special_tags is
  'Special back-office business classifications; independent of business_categories. Public RLS excludes owner.';
comment on table public.business_special_tag_events is
  'Append-only-by-privilege history of special business tag status changes.';
