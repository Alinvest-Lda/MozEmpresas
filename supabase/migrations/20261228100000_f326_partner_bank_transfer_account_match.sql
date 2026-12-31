-- F3.26: bind a confirmed campaign payment to the same Partner account as its order.
-- A matching payment id/method/amount is insufficient if the underlying payment
-- belongs to a different Partner organisation.
do $migration$
declare
  v_definition text;
  v_anchor constant text := $anchor$if not found or v_order.payment_method<>'BANK_TRANSFER' or v_order.status<>'PENDING' or v_order.financial_payment_id is distinct from p_payment_id or v_order.amount_mzn<>v_payment.amount_mzn then raise exception 'CAMPAIGN_PAYMENT_ORDER_MISMATCH'; end if;$anchor$;
  v_replacement constant text := $replacement$if not found or v_order.payment_method<>'BANK_TRANSFER' or v_order.status<>'PENDING' or v_order.financial_payment_id is distinct from p_payment_id or v_order.amount_mzn<>v_payment.amount_mzn or v_order.account_id is distinct from v_payment.partner_account_id then raise exception 'CAMPAIGN_PAYMENT_ORDER_MISMATCH'; end if;$replacement$;
begin
  select pg_get_functiondef(
    'public.admin_confirm_partner_bank_transfer(uuid,text)'::regprocedure
  ) into v_definition;

  if length(v_definition)-length(replace(v_definition,v_anchor,'')) <> length(v_anchor) then
    raise exception 'F326_PARTNER_PAYMENT_ACCOUNT_GUARD_ANCHOR_MISMATCH';
  end if;

  execute replace(v_definition,v_anchor,v_replacement);
end
$migration$;

revoke all on function public.admin_confirm_partner_bank_transfer(uuid,text) from public,anon;
grant execute on function public.admin_confirm_partner_bank_transfer(uuid,text) to authenticated;
