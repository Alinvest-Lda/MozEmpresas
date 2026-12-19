-- F3.78: shared business contacts and relationship pipeline.
create table if not exists public.business_contacts (
 id uuid primary key default gen_random_uuid(),
 business_id uuid not null references public.businesses(id) on delete cascade,
 full_name text not null check(length(trim(full_name)) between 2 and 160),
 organization text, position text, email text, phone text, source text,
 status text not null default 'NEW' check(status in ('NEW','CONTACTED','QUALIFIED','PROPOSAL','WON','LOST')),
 assigned_to uuid references public.profiles(id) on delete set null,
 notes text, created_by uuid not null references public.profiles(id),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 constraint business_contact_email_length check(email is null or length(email)<=254),
 constraint business_contact_phone_length check(phone is null or length(phone)<=40),
 constraint business_contact_notes_length check(notes is null or length(notes)<=4000)
);
create index if not exists business_contacts_business_status_idx on public.business_contacts(business_id,status,updated_at desc);
create index if not exists business_contacts_assignee_idx on public.business_contacts(business_id,assigned_to,updated_at desc);
create unique index if not exists business_contacts_business_email_unique on public.business_contacts(business_id,lower(email)) where email is not null and length(trim(email))>0;
create table if not exists public.business_contact_interactions (
 id uuid primary key default gen_random_uuid(),
 contact_id uuid not null references public.business_contacts(id) on delete cascade,
 business_id uuid not null references public.businesses(id) on delete cascade,
 actor_id uuid not null references public.profiles(id),
 interaction_type text not null check(interaction_type in ('CALL','EMAIL','MEETING','MESSAGE','NOTE','STATUS_CHANGE')),
 summary text not null check(length(trim(summary)) between 1 and 2000),
 next_action_at timestamptz, created_at timestamptz not null default now()
);
create index if not exists business_contact_interactions_contact_idx on public.business_contact_interactions(contact_id,created_at desc);
alter table public.business_contacts enable row level security;
alter table public.business_contact_interactions enable row level security;
revoke all on public.business_contacts,public.business_contact_interactions from public,anon;
grant select,insert,update on public.business_contacts to authenticated;
grant select,insert on public.business_contact_interactions to authenticated;
drop policy if exists business_contacts_team_read on public.business_contacts;
create policy business_contacts_team_read on public.business_contacts for select to authenticated using (
 exists(select 1 from public.business_members bm where bm.business_id=business_contacts.business_id and bm.user_id=auth.uid())
 or exists(select 1 from public.businesses b where b.id=business_contacts.business_id and b.owner_id=auth.uid())
);
drop policy if exists business_contacts_manager_insert on public.business_contacts;
create policy business_contacts_manager_insert on public.business_contacts for insert to authenticated with check (
 created_by=auth.uid() and exists(select 1 from public.businesses b where b.id=business_contacts.business_id and b.archived_at is null and
 (b.owner_id=auth.uid() or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=auth.uid() and bm.role in ('owner','admin','operator'))))
 and (assigned_to is null or exists(select 1 from public.business_members bm where bm.business_id=business_contacts.business_id and bm.user_id=assigned_to))
);
drop policy if exists business_contacts_manager_update on public.business_contacts;
create policy business_contacts_manager_update on public.business_contacts for update to authenticated using (
 exists(select 1 from public.businesses b where b.id=business_contacts.business_id and b.archived_at is null and
 (b.owner_id=auth.uid() or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=auth.uid() and bm.role in ('owner','admin','operator'))))
) with check (
 exists(select 1 from public.businesses b where b.id=business_contacts.business_id and b.archived_at is null and
 (b.owner_id=auth.uid() or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=auth.uid() and bm.role in ('owner','admin','operator'))))
 and (assigned_to is null or exists(select 1 from public.business_members bm where bm.business_id=business_contacts.business_id and bm.user_id=assigned_to))
);
drop policy if exists business_contact_interactions_team_read on public.business_contact_interactions;
create policy business_contact_interactions_team_read on public.business_contact_interactions for select to authenticated using (
 exists(select 1 from public.business_members bm where bm.business_id=business_contact_interactions.business_id and bm.user_id=auth.uid())
 or exists(select 1 from public.businesses b where b.id=business_contact_interactions.business_id and b.owner_id=auth.uid())
);
drop policy if exists business_contact_interactions_manager_insert on public.business_contact_interactions;
create policy business_contact_interactions_manager_insert on public.business_contact_interactions for insert to authenticated with check (
 actor_id=auth.uid() and exists(select 1 from public.business_contacts c where c.id=contact_id and c.business_id=business_contact_interactions.business_id)
 and exists(select 1 from public.businesses b where b.id=business_contact_interactions.business_id and b.archived_at is null and
 (b.owner_id=auth.uid() or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=auth.uid() and bm.role in ('owner','admin','operator'))))
);
create or replace function public.guard_business_contact_scope_f378() returns trigger language plpgsql security invoker set search_path=pg_catalog,public,auth,pg_temp as $$
begin
 if tg_op='UPDATE' and new.business_id is distinct from old.business_id then raise exception 'BUSINESS_CONTACT_ORGANIZATION_IMMUTABLE' using errcode='23514'; end if;
 if new.assigned_to is not null and not exists(select 1 from public.business_members bm where bm.business_id=new.business_id and bm.user_id=new.assigned_to)
 and not exists(select 1 from public.businesses b where b.id=new.business_id and b.owner_id=new.assigned_to) then
 raise exception 'BUSINESS_CONTACT_ASSIGNEE_NOT_MEMBER' using errcode='23514'; end if;
 new.updated_at:=now(); return new; end $$;
revoke all on function public.guard_business_contact_scope_f378() from public,anon,authenticated;
drop trigger if exists business_contact_scope_guard on public.business_contacts;
create trigger business_contact_scope_guard before insert or update on public.business_contacts for each row execute function public.guard_business_contact_scope_f378();
-- Atomic status transition and history event.
create or replace function public.transition_business_contact_status_f378(p_contact_id uuid,p_status text)
returns void language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp as $$
declare v_actor uuid:=auth.uid(); v_business uuid; v_old_status text;
begin
 if v_actor is null or p_status not in ('NEW','CONTACTED','QUALIFIED','PROPOSAL','WON','LOST') then
  raise exception 'INVALID_BUSINESS_CONTACT_TRANSITION' using errcode='22023';
 end if;
 select c.business_id,c.status into v_business,v_old_status
 from public.business_contacts c where c.id=p_contact_id for update;
 if v_business is null then raise exception 'BUSINESS_CONTACT_NOT_FOUND' using errcode='P0002'; end if;
 if not exists(select 1 from public.businesses b where b.id=v_business and b.archived_at is null and
  (b.owner_id=v_actor or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=v_actor and bm.role in ('owner','admin','operator')))) then
  raise exception 'BUSINESS_CONTACT_MANAGEMENT_REQUIRED' using errcode='42501';
 end if;
 if v_old_status=p_status then return; end if;
 update public.business_contacts set status=p_status,updated_at=now() where id=p_contact_id;
 insert into public.business_contact_interactions(contact_id,business_id,actor_id,interaction_type,summary)
 values(p_contact_id,v_business,v_actor,'STATUS_CHANGE','Estado alterado de '||v_old_status||' para '||p_status||'.');
end $$;
revoke all on function public.transition_business_contact_status_f378(uuid,text) from public,anon;
grant execute on function public.transition_business_contact_status_f378(uuid,text) to authenticated;
