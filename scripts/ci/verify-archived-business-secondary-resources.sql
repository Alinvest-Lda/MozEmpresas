\set ON_ERROR_STOP on

-- Active business owners retain normal listing/media operations.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
set role authenticated;
do $active_listing_ops$
declare v_count integer;
begin
  select count(*) into v_count from public.listing_attachments
  where id='40000000-0000-4000-8000-000000000001';
  if v_count<>1 then raise exception 'active listing attachment is not readable'; end if;
  insert into public.listing_attachments(listing_id,storage_path,file_name,mime_type,kind)
  values('30000000-0000-4000-8000-000000000001','business/active/new.pdf','new.pdf','application/pdf','DOCUMENT');
  insert into public.listing_media(listing_id,storage_path)
  values('30000000-0000-4000-8000-000000000001','business/active/new.jpg');
  insert into public.business_buyer_interests(business_id,listing_type)
  values('20000000-0000-4000-8000-000000000001','SERVICE');
  insert into public.business_partner_relationships(business_id,partner_business_id)
  values('20000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000003');
  insert into public.service_requests(service_id,requester_user_id,requester_business_id)
  values('b0000000-0000-4000-8000-000000000001',auth.uid(),'20000000-0000-4000-8000-000000000001');
end
$active_listing_ops$;
reset role;

-- Archived owners retain historical lead/request/relationship records, but not
-- private listing assets or new business operations.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',false);
set role authenticated;
do $archived_history$
declare v_count integer;
begin
  select count(*) into v_count from public.business_buyer_interests
  where id='60000000-0000-4000-8000-000000000001';
  if v_count<>1 then raise exception 'archived business lost historical buyer interest read'; end if;
  select count(*) into v_count from public.service_requests
  where id='a0000000-0000-4000-8000-000000000001';
  if v_count<>1 then raise exception 'archived business lost historical service request read'; end if;
  select count(*) into v_count from public.business_partner_relationships
  where id='70000000-0000-4000-8000-000000000001';
  if v_count<>1 then raise exception 'archived business lost historical partner relationship read'; end if;
  select count(*) into v_count from public.business_promotion_targets
  where id='90000000-0000-4000-8000-000000000001';
  if v_count<>1 then raise exception 'archived business lost historical promotion target read'; end if;

  select count(*) into v_count from public.listing_attachments
  where id='40000000-0000-4000-8000-000000000002';
  if v_count<>0 then raise exception 'archived owner can read private listing attachment'; end if;
  select count(*) into v_count from public.listing_media
  where id='50000000-0000-4000-8000-000000000002';
  if v_count<>0 then raise exception 'archived owner can read private listing media'; end if;

  begin
    insert into public.listing_attachments(listing_id,storage_path,file_name,mime_type,kind)
    values('30000000-0000-4000-8000-000000000002','business/archived/new.pdf','new.pdf','application/pdf','DOCUMENT');
    raise exception 'archived owner unexpectedly added listing attachment';
  exception when insufficient_privilege then null;
  end;

  begin
    insert into public.listing_media(listing_id,storage_path)
    values('30000000-0000-4000-8000-000000000002','business/archived/new.jpg');
    raise exception 'archived owner unexpectedly added listing media';
  exception when insufficient_privilege then null;
  end;

  begin
    insert into public.business_buyer_interests(business_id,listing_type)
    values('20000000-0000-4000-8000-000000000002','PRODUCT');
    raise exception 'archived owner unexpectedly created buyer interest';
  exception when insufficient_privilege then null;
  end;

  begin
    insert into public.business_partner_relationships(business_id,partner_business_id)
    values('20000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000003');
    raise exception 'archived owner unexpectedly created partner relationship';
  exception when insufficient_privilege then null;
  end;

  begin
    insert into public.business_partner_relationships(business_id,partner_business_id)
    values('20000000-0000-4000-8000-000000000003','20000000-0000-4000-8000-000000000002');
    raise exception 'active business unexpectedly linked archived partner';
  exception when insufficient_privilege then null;
  end;

  begin
    insert into public.business_promotion_targets(promotion_id,target_type,target_value)
    values('80000000-0000-4000-8000-000000000001','LOCATION','MATOLA');
    raise exception 'archived owner unexpectedly created promotion target';
  exception when insufficient_privilege then null;
  end;

  begin
    insert into public.service_requests(service_id,requester_user_id,requester_business_id)
    values('b0000000-0000-4000-8000-000000000001',auth.uid(),'20000000-0000-4000-8000-000000000002');
    raise exception 'archived owner unexpectedly created service request';
  exception when insufficient_privilege then null;
  end;
end
$archived_history$;
reset role;

-- Anonymous users can read public media only for published listings of active businesses.
set role anon;
do $public_media$
declare v_count integer;
begin
  select count(*) into v_count from public.listing_attachments
  where id='40000000-0000-4000-8000-000000000001';
  if v_count<>1 then raise exception 'public cannot read active published attachment'; end if;
  select count(*) into v_count from public.listing_attachments
  where id='40000000-0000-4000-8000-000000000002';
  if v_count<>0 then raise exception 'public can read archived business attachment'; end if;
  select count(*) into v_count from public.listing_media
  where id='50000000-0000-4000-8000-000000000001';
  if v_count<>1 then raise exception 'public cannot read active published listing media'; end if;
  select count(*) into v_count from public.listing_media
  where id='50000000-0000-4000-8000-000000000002';
  if v_count<>0 then raise exception 'public can read archived business listing media'; end if;
  select count(*) into v_count from storage.objects
  where bucket_id='listing-media' and name='business/archived/file.pdf';
  if v_count<>0 then raise exception 'public can read archived business Storage object'; end if;
end
$public_media$;
reset role;

-- Super Admin can still inspect archived attachment metadata and storage objects.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000003',false);
set role authenticated;
do $super_admin_read$
declare v_count integer;
begin
  select count(*) into v_count from public.listing_attachments
  where id='40000000-0000-4000-8000-000000000002';
  if v_count<>1 then raise exception 'Super Admin lost archived attachment review access'; end if;
  select count(*) into v_count from storage.objects
  where bucket_id='listing-media' and name='business/archived/file.pdf';
  if v_count<>1 then raise exception 'Super Admin lost archived Storage review access'; end if;
end
$super_admin_read$;
reset role;

-- The uploader's UUID-prefix path remains readable for safe upload compensation.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',false);
set role authenticated;
do $uploader_prefix$
declare v_count integer;
begin
  select count(*) into v_count from storage.objects
  where bucket_id='listing-media'
    and name='10000000-0000-4000-8000-000000000002/pending-upload.pdf';
  if v_count<>1 then raise exception 'uploader lost own-prefix upload cleanup access'; end if;
end
$uploader_prefix$;
reset role;
