-- Retire external Partner proof submission and access while preserving historical evidence.
-- The internal Super Admin route remains the only application-level reader of old orders.

drop policy if exists "partner campaign proof upload" on storage.objects;
drop policy if exists "partner campaign proof read" on storage.objects;
drop function if exists public.can_upload_partner_payment_proof(text);

drop policy if exists "partner ad payment order owner read" on public.partner_ad_payment_orders;
drop policy if exists "partner ad payment order superadmin read" on public.partner_ad_payment_orders;
create policy "partner ad payment order superadmin read"
on public.partner_ad_payment_orders for select to authenticated
using (public.is_super_admin());

comment on table public.partner_ad_payment_orders is
  'Historical Partner campaign payment orders retained for internal financial reconciliation. External Partner initiation and proof submission are retired.';
