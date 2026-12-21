-- B6.13: serialize direct Storage uploads so one payment order cannot accumulate orphan proofs.
-- The application route already handles the upload/metadata race; this guard protects
-- callers that use the Storage API directly with an authenticated JWT.
create or replace function public.can_upload_partner_payment_proof(p_order_id text)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, storage
as $function$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null or p_order_id is null or length(p_order_id)<>36 then
    return false;
  end if;

  -- Check membership before taking a lock so unrelated users cannot lock arbitrary orders.
  if not exists (
    select 1
    from public.partner_ad_payment_orders o
    join public.partner_account_members m on m.account_id=o.account_id
    where o.id::text=p_order_id
      and o.payment_method='BANK_TRANSFER'
      and o.status='PENDING'
      and o.proof_path is null
      and m.user_id=v_user
      and m.active=true
  ) then
    return false;
  end if;

  -- Serialize concurrent uploads for the same eligible order until the Storage insert commits.
  perform pg_advisory_xact_lock(
    hashtextextended('partner-payment-proof:' || p_order_id, 0)
  );

  return not exists (
    select 1
    from storage.objects so
    where so.bucket_id='partner-payment-proofs'
      and (storage.foldername(so.name))[2]=p_order_id
  ) and exists (
    select 1
    from public.partner_ad_payment_orders o
    join public.partner_account_members m on m.account_id=o.account_id
    where o.id::text=p_order_id
      and o.payment_method='BANK_TRANSFER'
      and o.status='PENDING'
      and o.proof_path is null
      and m.user_id=v_user
      and m.active=true
  );
end;
$function$;

revoke all on function public.can_upload_partner_payment_proof(text) from public, anon;
grant execute on function public.can_upload_partner_payment_proof(text) to authenticated;

drop policy if exists "partner campaign proof upload" on storage.objects;
create policy "partner campaign proof upload"
on storage.objects for insert to authenticated
with check (
  bucket_id='partner-payment-proofs'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and public.can_upload_partner_payment_proof((storage.foldername(name))[2])
);
