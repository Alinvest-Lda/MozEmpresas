\set ON_ERROR_STOP on
set role anon;
do $anonymous$
begin
  if not has_table_privilege('anon','public.business_categories','SELECT')
     or not has_table_privilege('anon','public.listing_categories','SELECT')
     or not has_table_privilege('anon','public.platform_services','SELECT')
     or not has_table_privilege('anon','public.businesses','SELECT')
     or not has_table_privilege('anon','public.listings','SELECT')
     or not has_table_privilege('anon','public.listing_media','SELECT') then
    raise exception 'ASSERTION_FAILED: anonymous public catalogue reads were removed';
  end if;
  if has_table_privilege('anon','public.business_categories','INSERT')
     or has_table_privilege('anon','public.listing_categories','UPDATE')
     or has_table_privilege('anon','public.platform_services','DELETE')
     or has_table_privilege('anon','public.businesses','UPDATE')
     or has_table_privilege('anon','public.listings','INSERT')
     or has_table_privilege('anon','public.listing_media','DELETE') then
    raise exception 'ASSERTION_FAILED: anonymous catalogue/directory DML remains';
  end if;
  if has_table_privilege('anon','public.advertising_requests','INSERT')
     or has_table_privilege('anon','public.advertising_requests','UPDATE')
     or has_table_privilege('anon','public.advertising_requests','DELETE') then
    raise exception 'ASSERTION_FAILED: anonymous advertising request DML remains';
  end if;
end
$anonymous$;
select count(*) from public.business_categories;
select count(*) from public.listings;
reset role;

do $authenticated$
begin
  if not has_table_privilege('authenticated','public.businesses','INSERT')
     or not has_table_privilege('authenticated','public.listings','UPDATE')
     or not has_table_privilege('authenticated','public.listing_media','DELETE') then
    raise exception 'ASSERTION_FAILED: authenticated business/listing workflows lost required grants';
  end if;
  if has_table_privilege('authenticated','public.advertising_requests','INSERT')
     or has_table_privilege('authenticated','public.advertising_requests','UPDATE')
     or has_table_privilege('authenticated','public.advertising_requests','DELETE') then
    raise exception 'ASSERTION_FAILED: advertising requests remain directly mutable';
  end if;
end
$authenticated$;
