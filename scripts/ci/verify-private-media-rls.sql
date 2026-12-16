
create or replace function public.assert_attachment_metadata_visible(p_table text, p_expected integer)
returns void language plpgsql
as $$
declare v_actual integer;
begin
  if p_table = 'listing_attachments' then
    select count(*) into v_actual from public.listing_attachments;
  elsif p_table = 'publication_attachments' then
    select count(*) into v_actual from public.publication_attachments;
  else
    raise exception 'Unsupported metadata table: %', p_table;
  end if;
  if v_actual <> p_expected then
    raise exception 'Metadata visibility mismatch for %: expected %, got %', p_table, p_expected, v_actual;
  end if;
end;
$$;
grant execute on function public.assert_attachment_metadata_visible(text, integer) to anon, authenticated;
create or replace function public.assert_storage_visible(p_bucket text, p_expected integer)
returns void language plpgsql
as $$
declare v_actual integer;
begin
  select count(*) into v_actual from storage.objects where bucket_id = p_bucket;
  if v_actual <> p_expected then
    raise exception 'Storage visibility mismatch for %: expected %, got %', p_bucket, p_expected, v_actual;
  end if;
end;
$$;
grant execute on function public.assert_storage_visible(text, integer) to anon, authenticated;

-- Anonymous: only published resources are visible.
select set_config('request.jwt.claim.sub','',false);
select set_config('request.jwt.claim.partner_account_id','',false);
select set_config('request.jwt.claim.partner_opportunity_role','',false);
set role anon;
select public.assert_storage_visible('listing-media',1);
select public.assert_storage_visible('publication-media',1);
select public.assert_attachment_metadata_visible('listing_attachments',1);
select public.assert_attachment_metadata_visible('publication_attachments',1);
reset role;

-- Authenticated outsider: no private object from another tenant.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',false);
set role authenticated;
select public.assert_storage_visible('listing-media',1);
select public.assert_storage_visible('publication-media',1);
select public.assert_attachment_metadata_visible('listing_attachments',1);
select public.assert_attachment_metadata_visible('publication_attachments',1);
reset role;

-- Listing owner: published plus own draft; never another owner's draft.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
set role authenticated;
select public.assert_storage_visible('listing-media',2);
select public.assert_storage_visible('publication-media',2);
select public.assert_attachment_metadata_visible('listing_attachments',2);
select public.assert_attachment_metadata_visible('publication_attachments',2);
reset role;

-- Business operator: access only to the listing belonging to their business.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);
set role authenticated;
select public.assert_storage_visible('listing-media',2);
select public.assert_storage_visible('publication-media',1);
select public.assert_attachment_metadata_visible('listing_attachments',2);
select public.assert_attachment_metadata_visible('publication_attachments',1);
reset role;

-- Partner user: only publications in the active partner account context.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000004',false);
select set_config('request.jwt.claim.partner_account_id','50000000-0000-4000-8000-000000000001',false);
select set_config('request.jwt.claim.partner_opportunity_role','editor',false);
set role authenticated;
select public.assert_storage_visible('listing-media',1);
select public.assert_storage_visible('publication-media',2);
select public.assert_attachment_metadata_visible('listing_attachments',1);
select public.assert_attachment_metadata_visible('publication_attachments',2);
reset role;

-- Active super administrator: all linked objects, including drafts.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000005',false);
select set_config('request.jwt.claim.partner_account_id','',false);
select set_config('request.jwt.claim.partner_opportunity_role','',false);
set role authenticated;
select public.assert_storage_visible('listing-media',4);
select public.assert_storage_visible('publication-media',5);
select public.assert_attachment_metadata_visible('listing_attachments',1);
select public.assert_attachment_metadata_visible('publication_attachments',5);
reset role;

-- Inactive super-admin membership must not confer elevated access.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000006',false);
set role authenticated;
select public.assert_storage_visible('listing-media',1);
select public.assert_storage_visible('publication-media',1);
select public.assert_attachment_metadata_visible('listing_attachments',1);
select public.assert_attachment_metadata_visible('publication_attachments',1);
reset role;

-- The migration must keep both buckets private.
do $$
begin
  if exists (select 1 from storage.buckets where id in ('listing-media','publication-media') and public) then
    raise exception 'A media bucket remained public';
  end if;
end;
$$;
