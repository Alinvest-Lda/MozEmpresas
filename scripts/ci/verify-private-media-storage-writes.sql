-- Exercise Storage object INSERT/DELETE RLS for both private media buckets.
-- This validates database policy enforcement, not the HTTP Storage API.

-- Link the seeded objects to owner-visible attachment metadata. Storage
-- SELECT/DELETE is intentionally constrained by the parent metadata policies.
insert into public.listing_attachments(listing_id, storage_path)
values ('10000000-0000-4000-8000-000000000002',
        '20000000-0000-4000-8000-000000000001/ci-delete-owner.pdf');
insert into public.publication_attachments(resource_id, resource_type, storage_path)
values ('40000000-0000-4000-8000-000000000002', 'OPPORTUNITY',
        '20000000-0000-4000-8000-000000000001/ci-delete-owner.pdf');

-- Seed owner-owned objects as the fixture/database owner.
insert into storage.objects(bucket_id, name) values
  ('listing-media','20000000-0000-4000-8000-000000000001/ci-delete-owner.pdf'),
  ('publication-media','20000000-0000-4000-8000-000000000001/ci-delete-owner.pdf');

-- Anonymous callers must not upload to either private bucket.
select set_config('request.jwt.claim.sub','',false);
set role anon;
do $$
begin
  begin
    insert into storage.objects(bucket_id,name)
    values ('listing-media','20000000-0000-4000-8000-000000000001/anon-denied.pdf');
    raise exception 'Anonymous listing-media upload unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into storage.objects(bucket_id,name)
    values ('publication-media','20000000-0000-4000-8000-000000000001/anon-denied.pdf');
    raise exception 'Anonymous publication-media upload unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;
end;
$$;
reset role;

-- An authenticated outsider cannot write into another user's folder or delete
-- the owner's existing objects.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',false);
set role authenticated;
do $$
declare v_rows integer;
begin
  begin
    insert into storage.objects(bucket_id,name)
    values ('listing-media','20000000-0000-4000-8000-000000000001/outsider-denied.pdf');
    raise exception 'Cross-tenant listing-media upload unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into storage.objects(bucket_id,name)
    values ('publication-media','20000000-0000-4000-8000-000000000001/outsider-denied.pdf');
    raise exception 'Cross-tenant publication-media upload unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;

  delete from storage.objects
   where bucket_id='listing-media'
     and name='20000000-0000-4000-8000-000000000001/ci-delete-owner.pdf';
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then raise exception 'Outsider deleted listing-media owner object'; end if;

  delete from storage.objects
   where bucket_id='publication-media'
     and name='20000000-0000-4000-8000-000000000001/ci-delete-owner.pdf';
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then raise exception 'Outsider deleted publication-media owner object'; end if;
end;
$$;
reset role;

-- The authenticated owner may upload to and delete from their own folder.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
set role authenticated;
insert into storage.objects(bucket_id,name) values
  ('listing-media','20000000-0000-4000-8000-000000000001/ci-owner-upload.pdf'),
  ('publication-media','20000000-0000-4000-8000-000000000001/ci-owner-upload.pdf');

delete from storage.objects
 where bucket_id='listing-media'
   and name='20000000-0000-4000-8000-000000000001/ci-delete-owner.pdf';
delete from storage.objects
 where bucket_id='publication-media'
   and name='20000000-0000-4000-8000-000000000001/ci-delete-owner.pdf';

reset role;

-- Verify persisted rows as the fixture/database owner. The authenticated
-- Storage SELECT policy correctly hides objects until attachment metadata exists.
do $$
begin
  if exists (
    select 1 from storage.objects
    where name='20000000-0000-4000-8000-000000000001/ci-delete-owner.pdf'
  ) then
    raise exception 'Owner deletion did not remove both seeded objects';
  end if;
  if not exists (
    select 1 from storage.objects
    where bucket_id='listing-media'
      and name='20000000-0000-4000-8000-000000000001/ci-owner-upload.pdf'
  ) then
    raise exception 'Owner listing-media upload was not persisted';
  end if;
  if not exists (
    select 1 from storage.objects
    where bucket_id='publication-media'
      and name='20000000-0000-4000-8000-000000000001/ci-owner-upload.pdf'
  ) then
    raise exception 'Owner publication-media upload was not persisted';
  end if;
end;
$$;

-- Fixture cleanup as the database owner, without weakening application policies.
delete from storage.objects
where name='20000000-0000-4000-8000-000000000001/ci-owner-upload.pdf';
delete from public.listing_attachments
where storage_path='20000000-0000-4000-8000-000000000001/ci-delete-owner.pdf';
delete from public.publication_attachments
where storage_path='20000000-0000-4000-8000-000000000001/ci-delete-owner.pdf';

-- Clean fixture objects outside the simulated user context.
delete from storage.objects where name like '%/ci-owner-upload.pdf';


-- Metadata rows must follow the same owner/manager boundary as the objects.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',false);
set role authenticated;
do $$
begin
  begin
    insert into public.listing_attachments(listing_id,storage_path)
    values ('10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000001/outsider-metadata.pdf');
    raise exception 'Outsider listing metadata insert unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.publication_attachments(resource_id,resource_type,storage_path)
    values ('40000000-0000-4000-8000-000000000002','OPPORTUNITY','20000000-0000-4000-8000-000000000001/outsider-metadata.pdf');
    raise exception 'Outsider publication metadata insert unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;
end;
$$;
reset role;

-- Resource owner can create and remove both kinds of metadata.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
set role authenticated;
insert into public.listing_attachments(listing_id,storage_path)
values ('10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000001/ci-owner-metadata.pdf');
insert into public.publication_attachments(resource_id,resource_type,storage_path)
values ('40000000-0000-4000-8000-000000000002','OPPORTUNITY','20000000-0000-4000-8000-000000000001/ci-owner-metadata.pdf');
delete from public.listing_attachments
 where storage_path='20000000-0000-4000-8000-000000000001/ci-owner-metadata.pdf';
delete from public.publication_attachments
 where storage_path='20000000-0000-4000-8000-000000000001/ci-owner-metadata.pdf';
reset role;

-- A business operator may attach files to listings managed by their business.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);
set role authenticated;
insert into public.listing_attachments(listing_id,storage_path)
values ('10000000-0000-4000-8000-000000000003','20000000-0000-4000-8000-000000000003/ci-operator-metadata.pdf');
delete from public.listing_attachments
 where storage_path='20000000-0000-4000-8000-000000000003/ci-operator-metadata.pdf';
reset role;
