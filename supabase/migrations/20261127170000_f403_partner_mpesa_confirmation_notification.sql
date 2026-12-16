-- F4.03: partner payment-order status notifications are owned by the
-- canonical AFTER UPDATE trigger installed by the B8 lifecycle notification
-- migration. Do not inject a second notification write into the settlement
-- function: doing so creates duplicates and couples payment settlement to
-- recipient lookup. Keep this historical migration safe and idempotent.
do $migration$
begin
  if to_regprocedure('public.confirm_mpesa_partner_ad_payment(text,text,numeric,text)') is null then
    raise exception 'F403_CONFIRM_FUNCTION_MISSING';
  end if;
end
$migration$;

revoke all on function public.confirm_mpesa_partner_ad_payment(text,text,numeric,text) from public,anon,authenticated;
grant execute on function public.confirm_mpesa_partner_ad_payment(text,text,numeric,text) to service_role;
