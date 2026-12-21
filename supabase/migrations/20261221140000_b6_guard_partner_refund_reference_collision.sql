-- Prevent refund references from colliding with any financial payment reference.
-- This keeps refund evidence globally distinguishable from collection transactions.
do $migration$
declare
  v_definition text;
  v_anchor constant text := $anchor$if v_reference in (v_order.provider_transaction_id,v_order.payment_reference) then raise exception 'INVALID_EXTERNAL_REFUND_REFERENCE'; end if;$anchor$;
  v_replacement constant text := $replacement$if v_reference in (v_order.provider_transaction_id,v_order.payment_reference)
    or exists (
      select 1 from public.financial_payments fp
      where fp.reference=v_reference or fp.provider_transaction_id=v_reference
    ) then raise exception 'INVALID_EXTERNAL_REFUND_REFERENCE'; end if;$replacement$;
  v_rewritten text;
begin
  select pg_get_functiondef(
    'public.admin_cancel_partner_ad_campaign(uuid,text,text)'::regprocedure
  ) into v_definition;

  if length(v_definition)-length(replace(v_definition,v_anchor,'')) <> length(v_anchor) then
    raise exception 'B6.5_REFUND_REFERENCE_GUARD_ANCHOR_MISMATCH';
  end if;

  v_rewritten:=replace(v_definition,v_anchor,v_replacement);
  execute v_rewritten;
end
$migration$;

revoke all on function public.admin_cancel_partner_ad_campaign(uuid,text,text) from public,anon;
grant execute on function public.admin_cancel_partner_ad_campaign(uuid,text,text) to authenticated;
