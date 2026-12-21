-- B8-T10: route listing lifecycle status writes exclusively through the
-- owner/business-scoped RPC. Direct profile edits retain only content columns.
create or replace function public.owner_change_listing_status_f375(
  p_listing_id uuid,
  p_new_status public.listing_status
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_listing public.listings%rowtype;
  v_manages_business boolean := false;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED' using errcode = '42501';
  end if;
  if p_listing_id is null or p_new_status is null then
    raise exception 'INVALID_LISTING_STATUS_INPUT' using errcode = '22023';
  end if;

  select * into v_listing
  from public.listings
  where id = p_listing_id
  for update;

  if not found then
    raise exception 'LISTING_NOT_FOUND' using errcode = 'P0002';
  end if;

  if v_listing.business_id is null then
    v_manages_business := v_listing.owner_id = v_actor;
  else
    select exists (
      select 1
      from public.businesses b
      where b.id = v_listing.business_id
        and b.archived_at is null
        and (
          b.owner_id = v_actor
          or exists (
            select 1 from public.business_members bm
            where bm.business_id = b.id
              and bm.user_id = v_actor
              and bm.role in ('owner','admin','operator')
          )
        )
    ) into v_manages_business;
  end if;

  if not v_manages_business then
    raise exception 'LISTING_FORBIDDEN' using errcode = '42501';
  end if;

  if v_listing.status = p_new_status then
    raise exception 'LISTING_STATUS_UNCHANGED' using errcode = '23514';
  end if;

  if not (
    (v_listing.status::text = 'DRAFT' and p_new_status::text in ('PUBLISHED','ARCHIVED'))
    or (v_listing.status::text = 'PUBLISHED' and p_new_status::text in ('PAUSED','SOLD_OUT','ARCHIVED'))
    or (v_listing.status::text = 'PAUSED' and p_new_status::text in ('PUBLISHED','SOLD_OUT','ARCHIVED'))
    or (v_listing.status::text = 'SOLD_OUT' and p_new_status::text in ('PUBLISHED','ARCHIVED'))
  ) then
    raise exception 'INVALID_LISTING_STATUS_TRANSITION' using errcode = '23514';
  end if;

  if p_new_status = 'PUBLISHED' and v_listing.business_id is not null and not exists (
    select 1 from public.businesses b
    where b.id = v_listing.business_id and b.archived_at is null
  ) then
    raise exception 'LISTING_BUSINESS_ARCHIVED' using errcode = '23514';
  end if;

  update public.listings
  set status = p_new_status, updated_at = now()
  where id = p_listing_id;

  return jsonb_build_object(
    'listing_id', p_listing_id,
    'from_status', v_listing.status::text,
    'to_status', p_new_status::text
  );
end;
$function$;

revoke all on function public.owner_change_listing_status_f375(uuid,public.listing_status)
  from public, anon, service_role;
grant execute on function public.owner_change_listing_status_f375(uuid,public.listing_status)
  to authenticated;

drop policy if exists "business managers update listings" on public.listings;
create policy "business managers update listings"
on public.listings for update to authenticated
using (
  (business_id is null and owner_id = (select auth.uid()))
  or (
    business_id in (select private.user_managed_business_ids())
    and exists (
      select 1 from public.businesses b
      where b.id = listings.business_id and b.archived_at is null
    )
  )
)
with check (
  (business_id is null and owner_id = (select auth.uid()))
  or (
    business_id in (select private.user_managed_business_ids())
    and exists (
      select 1 from public.businesses b
      where b.id = listings.business_id and b.archived_at is null
    )
  )
);

revoke update on public.listings from public, anon, authenticated;
grant update (title, description, type, business_id, category_id, location, price, currency, slug, updated_at)
  on public.listings to authenticated;
