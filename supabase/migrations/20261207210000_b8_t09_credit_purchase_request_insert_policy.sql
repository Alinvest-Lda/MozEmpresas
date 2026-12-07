-- B8-T09: restore the authenticated credit-purchase request path with
-- database-enforced identity, business authority, package pricing and proof
-- ownership. The previous write-lockdown removed mutation access but the live
-- policy inventory shows no INSERT policy, while the application still uses
-- the authenticated client to create the initial request.
drop policy if exists "credit purchase requester create validated" on public.credit_purchase_requests;
create policy "credit purchase requester create validated"
on public.credit_purchase_requests
for insert
to authenticated
with check (
  requester_user_id = (select auth.uid())
  and payment_reference ~ '^ME[A-F0-9]{12}
  and exists (
    select 1
    from public.credit_packages cp
    where cp.id = credit_purchase_requests.package_id
      and cp.active = true
      and cp.price_mzn = credit_purchase_requests.amount_mzn
      and cp.credit_volume = credit_purchase_requests.credits
  )
  and exists (
    select 1
    from public.businesses b
    where b.id = credit_purchase_requests.business_id
      and b.archived_at is null
      and (
        b.owner_id = (select auth.uid())
        or exists (
          select 1
          from public.business_members bm
          where bm.business_id = b.id
            and bm.user_id = (select auth.uid())
            and bm.role in ('owner','admin','operator')
        )
      )
  )
  and (
    (
      payment_method = 'MPESA'
      and status = 'PAYMENT_PENDING'
      and proof_path is null
    )
    or
    (
      payment_method = 'BANK_TRANSFER'
      and status = 'REQUESTED'
      and proof_path ~ (
        '^' || (select auth.uid())::text ||
        '/[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}[.](jpg|png|webp|pdf)$'
      )
      and exists (
        select 1
        from storage.objects so
        where so.bucket_id = 'payment-proofs'
          and so.name = credit_purchase_requests.proof_path
          and split_part(so.name, '/', 1) = (select auth.uid())::text
      )
    )
  )
);

revoke insert on public.credit_purchase_requests from public, anon;
grant insert on public.credit_purchase_requests to authenticated, service_role;

  and provider_transaction_id is null
  and payment_confirmed_at is null
  and created_at = transaction_timestamp()
  and updated_at = transaction_timestamp()
  and length(coalesce(notes, '')) <= 2000
  and exists (
    select 1
    from public.credit_packages cp
    where cp.id = credit_purchase_requests.package_id
      and cp.active = true
      and cp.price_mzn = credit_purchase_requests.amount_mzn
      and cp.credit_volume = credit_purchase_requests.credits
  )
  and exists (
    select 1
    from public.businesses b
    where b.id = credit_purchase_requests.business_id
      and b.archived_at is null
      and (
        b.owner_id = (select auth.uid())
        or exists (
          select 1
          from public.business_members bm
          where bm.business_id = b.id
            and bm.user_id = (select auth.uid())
            and bm.role in ('owner','admin','operator')
        )
      )
  )
  and (
    (
      payment_method = 'MPESA'
      and status = 'PAYMENT_PENDING'
      and proof_path is null
    )
    or
    (
      payment_method = 'BANK_TRANSFER'
      and status = 'REQUESTED'
      and proof_path ~ (
        '^' || (select auth.uid())::text ||
        '/[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.(jpg|png|webp|pdf)$'
      )
      and exists (
        select 1
        from storage.objects so
        where so.bucket_id = 'payment-proofs'
          and so.name = credit_purchase_requests.proof_path
          and split_part(so.name, '/', 1) = (select auth.uid())::text
      )
    )
  )
);

revoke insert on public.credit_purchase_requests from public, anon;
grant insert on public.credit_purchase_requests to authenticated, service_role;
