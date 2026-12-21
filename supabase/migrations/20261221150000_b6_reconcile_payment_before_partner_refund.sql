-- Reconcile the paid partner campaign order with its underlying confirmed financial payment
-- before recording any credit or external refund adjustment.
do $migration$
declare
  v_definition text;
  v_declare_anchor constant text := $anchor$ v_wallet public.business_credit_wallets%rowtype; v_adjustment uuid; v_reference text:=$anchor$;
  v_declare_replacement constant text := $replacement$ v_wallet public.business_credit_wallets%rowtype; v_payment public.financial_payments%rowtype; v_adjustment uuid; v_reference text:=$replacement$;
  v_check_anchor constant text := $anchor$if not found or v_order.status<>'PAID' then raise exception 'CAMPAIGN_NOT_SETTLED'; end if;$anchor$;
  v_check_replacement constant text := $replacement$if not found or v_order.status<>'PAID' then raise exception 'CAMPAIGN_NOT_SETTLED'; end if;
 select * into v_payment from public.financial_payments where id=v_order.financial_payment_id for update;
 if not found or v_payment.status<>'CONFIRMED'
   or v_payment.method is distinct from v_order.payment_method
   or v_payment.partner_account_id is distinct from v_order.account_id
   or v_payment.amount_mzn is distinct from v_order.amount_mzn then
   raise exception 'CAMPAIGN_PAYMENT_NOT_CONFIRMED';
 end if;$replacement$;
  v_rewritten text;
begin
  select pg_get_functiondef(
    'public.admin_cancel_partner_ad_campaign(uuid,text,text)'::regprocedure
  ) into v_definition;

  if length(v_definition)-length(replace(v_definition,v_declare_anchor,'')) <> length(v_declare_anchor)
    or length(v_definition)-length(replace(v_definition,v_check_anchor,'')) <> length(v_check_anchor) then
    raise exception 'B6.6_PARTNER_REFUND_PAYMENT_GUARD_ANCHOR_MISMATCH';
  end if;

  v_rewritten:=replace(v_definition,v_declare_anchor,v_declare_replacement);
  v_rewritten:=replace(v_rewritten,v_check_anchor,v_check_replacement);
  execute v_rewritten;
end
$migration$;

revoke all on function public.admin_cancel_partner_ad_campaign(uuid,text,text) from public,anon;
grant execute on function public.admin_cancel_partner_ad_campaign(uuid,text,text) to authenticated;
