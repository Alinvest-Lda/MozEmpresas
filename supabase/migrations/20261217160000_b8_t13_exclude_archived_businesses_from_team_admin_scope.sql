-- B8-T13: enforce archived-business boundaries across team, listing, portfolio and advertising access.
-- Security Definer helpers remain in the private schema with a fixed empty search_path.

create or replace function private.user_managed_business_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $function$
  select b.id
  from public.businesses b
  where b.owner_id = (select auth.uid())
    and b.archived_at is null
  union
  select bm.business_id
  from public.business_members bm
  join public.businesses b on b.id = bm.business_id
  where bm.user_id = (select auth.uid())
    and bm.role in ('owner','admin','operator')
    and b.archived_at is null
$function$;

create or replace function private.user_administered_business_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $function$
  select b.id
  from public.businesses b
  where b.owner_id = (select auth.uid())
    and b.archived_at is null
  union
  select bm.business_id
  from public.business_members bm
  join public.businesses b on b.id = bm.business_id
  where bm.user_id = (select auth.uid())
    and bm.role in ('owner','admin')
    and b.archived_at is null
$function$;

revoke all on function private.user_managed_business_ids() from public, anon;
revoke all on function private.user_administered_business_ids() from public, anon;
grant usage on schema private to authenticated;
grant execute on function private.user_managed_business_ids() to authenticated;
grant execute on function private.user_administered_business_ids() to authenticated;

-- Owners can archive an active business, but cannot edit or restore an archived
-- business directly. Restoration must use the audited Super Admin RPC.
drop policy if exists businesses_owner_update on public.businesses;
create policy businesses_owner_update on public.businesses
for update to authenticated
using (owner_id = (select auth.uid()) and archived_at is null)
with check (owner_id = (select auth.uid()));

create or replace function public.guard_business_archive_restore_b8_t13()
returns trigger
language plpgsql
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_is_super_admin boolean := v_actor is not null and exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  );
begin
  if old.archived_at is not null and new.archived_at is null
     and not (current_user = 'postgres' and v_is_super_admin) then
    raise exception 'BUSINESS_RESTORE_REQUIRES_ADMIN_WORKFLOW' using errcode = '42501';
  end if;
  return new;
end;
$function$;

revoke all on function public.guard_business_archive_restore_b8_t13() from public, anon, authenticated;
drop trigger if exists guard_business_archive_restore_b8_t13 on public.businesses;
create trigger guard_business_archive_restore_b8_t13
before update of archived_at on public.businesses
for each row execute function public.guard_business_archive_restore_b8_t13();

-- Linked listings of archived businesses cannot be created, edited, detached or deleted
-- through ordinary owner/member table access. Standalone listings remain manageable.
drop policy if exists "business managers update listings" on public.listings;
create policy "business managers update listings" on public.listings
for update to authenticated
using (
  (business_id is null and owner_id = (select auth.uid()))
  or business_id in (select private.user_managed_business_ids())
)
with check (
  (business_id is null and owner_id = (select auth.uid()))
  or business_id in (select private.user_managed_business_ids())
);

drop policy if exists "business managers delete listings" on public.listings;
create policy "business managers delete listings" on public.listings
for delete to authenticated
using (
  (business_id is null and owner_id = (select auth.uid()))
  or business_id in (select private.user_managed_business_ids())
);

-- Portfolio writes and public reads require an active, public business respectively.
drop policy if exists "business owners manage portfolio" on public.business_portfolio_media;
create policy "business owners manage portfolio" on public.business_portfolio_media
for all to authenticated
using (
  exists (
    select 1 from public.businesses b
    where b.id = business_portfolio_media.business_id
      and b.owner_id = (select auth.uid())
      and b.archived_at is null
  )
)
with check (
  exists (
    select 1 from public.businesses b
    where b.id = business_portfolio_media.business_id
      and b.owner_id = (select auth.uid())
      and b.archived_at is null
  )
);

drop policy if exists "public can read business portfolio" on public.business_portfolio_media;
create policy "public can read business portfolio" on public.business_portfolio_media
for select to anon, authenticated
using (
  exists (
    select 1 from public.businesses b
    where b.id = business_portfolio_media.business_id
      and b.is_public = true
      and b.archived_at is null
  )
);

-- Subscription reads and listing reads must follow the same active-business boundary.
-- Earlier permissive SELECT policies queried membership/ownership directly and could
-- continue exposing archived-business records even after manager scope was narrowed.
drop policy if exists "service subscriptions owner read" on public.platform_service_subscriptions;
create policy "service subscriptions owner read"
  on public.platform_service_subscriptions
  for select
  to authenticated
  using (
    exists (
      select 1 from public.businesses b
      where b.id = platform_service_subscriptions.business_id
        and b.owner_id = (select auth.uid())
        and b.archived_at is null
    )
    or exists (
      select 1
      from public.business_members bm
      join public.businesses b on b.id = bm.business_id
      where bm.business_id = platform_service_subscriptions.business_id
        and bm.user_id = (select auth.uid())
        and bm.role in ('owner','admin','operator')
        and b.archived_at is null
    )
    or public.is_super_admin()
  );

drop policy if exists "published listings are readable" on public.listings;
create policy "published listings are readable"
  on public.listings
  for select
  to anon, authenticated
  using (
    status = 'PUBLISHED'
    and (
      business_id is null
      or exists (
        select 1 from public.businesses b
        where b.id = listings.business_id
          and b.archived_at is null
      )
    )
  );

drop policy if exists "business managers read listings" on public.listings;
create policy "business managers read listings"
  on public.listings
  for select
  to authenticated
  using (
    (business_id is null and owner_id = (select auth.uid()))
    or business_id in (select private.user_managed_business_ids())
  );

-- Keep the platform-staff policy narrowly scoped. Public, owner and manager
-- visibility is handled by the policies above, which enforce active business state.
drop policy if exists "platform staff read listings" on public.listings;
create policy "platform staff read listings"
  on public.listings
  for select
  to authenticated
  using (
    exists (
      select 1 from public.platform_members pm
      where pm.user_id = (select auth.uid())
        and pm.active = true
        and pm.role = 'super_admin'
    )
  );

-- Advertising writes must use the audited, payment-aware RPC lifecycle.
-- Authenticated users retain SELECT for their campaign history, but cannot
-- forge ACTIVE/PENDING campaigns or bypass wallet/payment settlement by DML.
revoke insert, update, delete on public.business_promotions from public, anon, authenticated;
grant select on public.business_promotions to authenticated;
