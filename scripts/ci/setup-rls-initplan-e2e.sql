-- Minimal schema with the twelve production policy predicates targeted by B8-T12.
do $roles$
begin
 if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;
create schema if not exists auth;
create or replace function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create table public.profiles(id uuid primary key,account_status text not null);
create table public.businesses(id uuid primary key,owner_id uuid not null,archived_at timestamptz);
create table public.business_members(business_id uuid not null,user_id uuid not null,role text not null);
create table public.business_contacts(id uuid primary key,business_id uuid not null,created_by uuid not null,assigned_to uuid);
create table public.business_contact_interactions(id uuid primary key,business_id uuid not null,contact_id uuid not null,actor_id uuid not null);
create table public.professional_connections(id uuid primary key,requester_id uuid not null,recipient_id uuid not null,status text not null,responded_at timestamptz);
create table public.professional_contact_notes(id uuid primary key,owner_id uuid not null,contact_user_id uuid not null);
create table public.professional_profiles(user_id uuid primary key,visibility text not null);
grant usage on schema public,auth to authenticated;
grant execute on function auth.uid() to authenticated;
grant select,insert,update on public.profiles,public.businesses,public.business_members,
 public.business_contacts,public.business_contact_interactions,public.professional_connections,
 public.professional_contact_notes,public.professional_profiles to authenticated;
alter table public.business_contact_interactions enable row level security;
alter table public.business_contacts enable row level security;
alter table public.professional_connections enable row level security;
alter table public.professional_contact_notes enable row level security;
alter table public.professional_profiles enable row level security;

create policy business_contact_interactions_manager_insert on public.business_contact_interactions
for insert to authenticated with check (
 actor_id=auth.uid() and exists(select 1 from public.business_contacts c
 where c.id=business_contact_interactions.contact_id and c.business_id=business_contact_interactions.business_id)
 and exists(select 1 from public.businesses b where b.id=business_contact_interactions.business_id
 and b.archived_at is null and (b.owner_id=auth.uid() or exists(select 1 from public.business_members bm
 where bm.business_id=b.id and bm.user_id=auth.uid() and bm.role in ('owner','admin','operator'))))
);
create policy business_contact_interactions_team_read on public.business_contact_interactions
for select to authenticated using (
 exists(select 1 from public.business_members bm where bm.business_id=business_contact_interactions.business_id and bm.user_id=auth.uid())
 or exists(select 1 from public.businesses b where b.id=business_contact_interactions.business_id and b.owner_id=auth.uid())
);
create policy business_contacts_manager_insert on public.business_contacts
for insert to authenticated with check (
 created_by=auth.uid() and exists(select 1 from public.businesses b where b.id=business_contacts.business_id
 and b.archived_at is null and (b.owner_id=auth.uid() or exists(select 1 from public.business_members bm
 where bm.business_id=b.id and bm.user_id=auth.uid() and bm.role in ('owner','admin','operator'))))
 and (assigned_to is null or exists(select 1 from public.business_members bm
 where bm.business_id=business_contacts.business_id and bm.user_id=business_contacts.assigned_to))
);
create policy business_contacts_manager_update on public.business_contacts
for update to authenticated using (
 exists(select 1 from public.businesses b where b.id=business_contacts.business_id
 and b.archived_at is null and (b.owner_id=auth.uid() or exists(select 1 from public.business_members bm
 where bm.business_id=b.id and bm.user_id=auth.uid() and bm.role in ('owner','admin','operator'))))
) with check (
 exists(select 1 from public.businesses b where b.id=business_contacts.business_id
 and b.archived_at is null and (b.owner_id=auth.uid() or exists(select 1 from public.business_members bm
 where bm.business_id=b.id and bm.user_id=auth.uid() and bm.role in ('owner','admin','operator'))))
 and (assigned_to is null or exists(select 1 from public.business_members bm
 where bm.business_id=business_contacts.business_id and bm.user_id=business_contacts.assigned_to))
);
create policy business_contacts_team_read on public.business_contacts
for select to authenticated using (
 exists(select 1 from public.business_members bm where bm.business_id=business_contacts.business_id and bm.user_id=auth.uid())
 or exists(select 1 from public.businesses b where b.id=business_contacts.business_id and b.owner_id=auth.uid())
);
create policy professional_connections_cancel on public.professional_connections
for update to authenticated using (requester_id=auth.uid() and status='PENDING')
with check (requester_id=auth.uid() and status='CANCELLED');
create policy professional_connections_read_participant on public.professional_connections
for select to authenticated using (requester_id=auth.uid() or recipient_id=auth.uid());
create policy professional_connections_respond on public.professional_connections
for update to authenticated using (recipient_id=auth.uid() and status='PENDING')
with check (recipient_id=auth.uid() and status in ('ACCEPTED','DECLINED') and responded_at is not null);
create policy professional_contact_notes_owner on public.professional_contact_notes
for all to authenticated using (
 owner_id=auth.uid() and exists(select 1 from public.professional_connections c
 where c.status='ACCEPTED' and ((c.requester_id=auth.uid() and c.recipient_id=professional_contact_notes.contact_user_id)
 or (c.recipient_id=auth.uid() and c.requester_id=professional_contact_notes.contact_user_id)))
) with check (
 owner_id=auth.uid() and exists(select 1 from public.professional_connections c
 where c.status='ACCEPTED' and ((c.requester_id=auth.uid() and c.recipient_id=professional_contact_notes.contact_user_id)
 or (c.recipient_id=auth.uid() and c.requester_id=professional_contact_notes.contact_user_id)))
);
create policy professional_profiles_insert_own on public.professional_profiles
for insert to authenticated with check (
 user_id=auth.uid() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.account_status='ACTIVE')
);
create policy professional_profiles_read on public.professional_profiles
for select to authenticated using (
 user_id=auth.uid()
 or (visibility='PUBLIC' and exists(select 1 from public.profiles p where p.id=professional_profiles.user_id and p.account_status='ACTIVE'))
 or (visibility='NETWORK' and exists(select 1 from public.professional_connections c where c.status='ACCEPTED'
 and ((c.requester_id=auth.uid() and c.recipient_id=professional_profiles.user_id)
 or (c.recipient_id=auth.uid() and c.requester_id=professional_profiles.user_id))))
);
create policy professional_profiles_update_own on public.professional_profiles
for update to authenticated using (user_id=auth.uid())
with check (user_id=auth.uid() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.account_status='ACTIVE'));
