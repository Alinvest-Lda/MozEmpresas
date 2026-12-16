-- F4.04: failure notifications are also emitted by the canonical
-- partner_ad_payment_orders status trigger. Avoid a second direct notification
-- insert inside the M-Pesa failure RPC.
do $migration$
begin
  if to_regprocedure('public.fail_mpesa_partner_ad_payment(text,text,numeric,text)') is null then
    raise exception 'F404_FAILURE_FUNCTION_MISSING';
  end if;
end
$migration$;

revoke all on function public.fail_mpesa_partner_ad_payment(text,text,numeric,text) from public,anon,authenticated;
grant execute on function public.fail_mpesa_partner_ad_payment(text,text,numeric,text) to service_role;
