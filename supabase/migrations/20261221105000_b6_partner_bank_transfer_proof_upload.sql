-- B6.2: secure partner-side bank transfer evidence submission.
-- The proof remains pending evidence only; it never confirms or activates a campaign.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values(
  'partner-payment-proofs',
  'partner-payment-proofs',
  false,
  10485760,
  array['application/pdf','image/jpeg','image/png']
)
on conflict(id) do update set
  public=false,
  file_size_limit=10485760,
  allowed_mime_types=excluded.allowed_mime_types;

alter table public.partner_ad_payment_orders
  add column if not exists proof_path text,
  add column if not exists proof_submitted_at timestamptz,
  add column if not exists proof_submitted_by uuid references auth.users(id) on delete restrict,
  add column if not exists proof_mime_type text,
  add column if not exists proof_size_bytes bigint;

alter table public.partner_ad_payment_orders
  drop constraint if exists partner_ad_payment_orders_proof_metadata_check;
alter table public.partner_ad_payment_orders
  add constraint partner_ad_payment_orders_proof_metadata_check check (
    (proof_path is null and proof_submitted_at is null and proof_submitted_by is null and proof_mime_type is null and proof_size_bytes is null)
    or
    (proof_path is not null and proof_submitted_at is not null and proof_submitted_by is not null
      and proof_mime_type is not null
      and proof_mime_type in ('application/pdf','image/jpeg','image/png')
      and proof_size_bytes is not null
      and proof_size_bytes between 1 and 10485760)
  );

create unique index if not exists partner_ad_payment_orders_proof_path_unique
  on public.partner_ad_payment_orders(proof_path) where proof_path is not null;

drop policy if exists "partner campaign proof upload" on storage.objects;
create policy "partner campaign proof upload"
on storage.objects for insert to authenticated
with check (
  bucket_id='partner-payment-proofs'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and exists (
    select 1
    from public.partner_ad_payment_orders o
    join public.partner_account_members m on m.account_id=o.account_id
    where o.id::text=(storage.foldername(name))[2]
      and o.payment_method='BANK_TRANSFER'
      and o.status='PENDING'
      and o.proof_path is null
      and m.user_id=(select auth.uid())
      and m.active=true
  )
);

drop policy if exists "partner campaign proof read" on storage.objects;
create policy "partner campaign proof read"
on storage.objects for select to authenticated
using (
  bucket_id='partner-payment-proofs'
  and exists (
    select 1
    from public.partner_ad_payment_orders o
    join public.partner_account_members m on m.account_id=o.account_id
    where o.proof_path=objects.name
      and m.user_id=(select auth.uid())
      and m.active=true
  )
);

drop policy if exists "partner campaign proof orphan delete" on storage.objects;
create policy "partner campaign proof orphan delete"
on storage.objects for delete to authenticated
using (
  bucket_id='partner-payment-proofs'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and not exists (
    select 1 from public.partner_ad_payment_orders o where o.proof_path=objects.name
  )
);

comment on column public.partner_ad_payment_orders.proof_path is
  'Private Storage path submitted by the partner as bank transfer evidence; never proof of settlement by itself.';
