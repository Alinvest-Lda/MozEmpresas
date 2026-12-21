-- Require the private bank-transfer proof to exist before confirming partner advertising payment.
-- The upload remains evidence only; settlement still requires an authenticated Super Admin decision.
do $migration$
declare
  v_definition text;
  v_anchor constant text := $anchor$if not found or v_order.payment_method<>'BANK_TRANSFER' or v_order.status<>'PENDING' or v_order.financial_payment_id is distinct from p_payment_id or v_order.amount_mzn<>v_payment.amount_mzn then raise exception 'CAMPAIGN_PAYMENT_ORDER_MISMATCH'; end if;$anchor$;
  v_replacement constant text := $replacement$if not found or v_order.payment_method<>'BANK_TRANSFER' or v_order.status<>'PENDING' or v_order.financial_payment_id is distinct from p_payment_id or v_order.amount_mzn<>v_payment.amount_mzn then raise exception 'CAMPAIGN_PAYMENT_ORDER_MISMATCH'; end if;
    if v_order.proof_path is null or not exists (
      select 1 from storage.objects so
      where so.bucket_id='partner-payment-proofs' and so.name=v_order.proof_path
    ) then raise exception 'BANK_TRANSFER_PROOF_REQUIRED'; end if;$replacement$;
  v_rewritten text;
begin
  select pg_get_functiondef(
    'public.admin_confirm_partner_bank_transfer(uuid,text)'::regprocedure
  ) into v_definition;

  if length(v_definition)-length(replace(v_definition,v_anchor,'')) <> length(v_anchor) then
    raise exception 'B6.3_BANK_TRANSFER_PROOF_GUARD_ANCHOR_MISMATCH';
  end if;

  v_rewritten:=replace(v_definition,v_anchor,v_replacement);
  execute v_rewritten;
end
$migration$;

revoke all on function public.admin_confirm_partner_bank_transfer(uuid,text) from public,anon;
grant execute on function public.admin_confirm_partner_bank_transfer(uuid,text) to authenticated;
