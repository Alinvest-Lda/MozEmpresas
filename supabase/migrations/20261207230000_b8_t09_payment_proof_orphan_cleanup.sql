-- Allow the authenticated requester to clean up a proof uploaded for a
-- credit-purchase request that failed before its database row was created.
-- Once a request references the object, only the trusted server/payment flow
-- may retain or manage that evidence.
drop policy if exists "payment proofs user delete orphan" on storage.objects;
create policy "payment proofs user delete orphan"
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'payment-proofs'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and not exists (
      select 1
      from public.credit_purchase_requests cpr
      where cpr.proof_path = objects.name
    )
  );
