\set ON_ERROR_STOP on
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;
create schema if not exists auth;
create or replace function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;

create table public.business_buyer_interests(
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null,
  category_id uuid,
  location text,
  listing_type text
);
alter table public.business_buyer_interests enable row level security;
grant select,insert,delete on public.business_buyer_interests to authenticated;
create policy buyer_interests_insert_own on public.business_buyer_interests
  for insert to authenticated with check(business_id=(select auth.uid()));
create policy buyer_interests_read_own on public.business_buyer_interests
  for select to authenticated using(business_id=(select auth.uid()));
create policy buyer_interests_delete_own on public.business_buyer_interests
  for delete to authenticated using(business_id=(select auth.uid()));

alter table public.business_buyer_interests
  add constraint business_buyer_interests_business_id_category_id_location_l_key
  unique (business_id,category_id,location,listing_type);
