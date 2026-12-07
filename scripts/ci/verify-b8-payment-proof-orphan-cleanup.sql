\set ON_ERROR_STOP on
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',false);

do $grant_checks$
begin
  if not has_table_privilege('authenticated','storage.objects','DELETE') then
    raise exception 'ASSERTION_FAILED: authenticated user lacks Storage DELETE privilege';
  end if;
  if has_table_privilege('anon','storage.objects','DELETE') then
    raise exception 'ASSERTION_FAILED: anonymous user has Storage DELETE privilege';
  end if;
end
$grant_checks$;

-- A newly uploaded but unreferenced proof can be removed after a failed
-- request insert, while referenced evidence and another user's object remain.
delete from storage.objects
where bucket_id='payment-proofs'
  and name='00000000-0000-4000-8000-000000000001/orphan.pdf';

delete from storage.objects
where bucket_id='payment-proofs'
  and name='00000000-0000-4000-8000-000000000001/linked.pdf';

delete from storage.objects
where bucket_id='payment-proofs'
  and name='00000000-0000-4000-8000-000000000002/other.pdf';

do $result_checks$
begin
  if exists (select 1 from storage.objects where name='00000000-0000-4000-8000-000000000001/orphan.pdf') then
    raise exception 'ASSERTION_FAILED: own unreferenced payment proof was not deleted';
  end if;
  if not exists (select 1 from storage.objects where name='00000000-0000-4000-8000-000000000001/linked.pdf') then
    raise exception 'ASSERTION_FAILED: referenced payment proof was deleted';
  end if;
  if exists (select 1 from storage.objects where name='00000000-0000-4000-8000-000000000002/other.pdf') then
    raise exception 'ASSERTION_FAILED: foreign payment proof is visible to current user';
  end if;
end
$result_checks$;
reset role;
