-- F4.05: return a stable outcome when an already-recorded partner campaign refund is retried.
-- A repeated administrative request must not create a second ledger movement or
-- appear as a new failure after the original refund has committed.
do $migration$
declare
  v_definition text;
  v_declare_anchor constant text := 'v_paid_at timestamptz; v_activation_deadline timestamptz;';
  v_declare_replacement constant text := 'v_existing_adjustment public.partner_ad_payment_adjustments%rowtype; v_paid_at timestamptz; v_activation_deadline timestamptz;';
  v_guard_anchor constant text := 'if exists(select 1 from public.partner_ad_payment_adjustments where campaign_id=p_campaign_id) then
   raise exception ''CAMPAIGN_ALREADY_REFUNDED'';
 end if;';
  v_guard_replacement constant text := 'select * into v_existing_adjustment
 from public.partner_ad_payment_adjustments
 where campaign_id=p_campaign_id
 limit 1;
 if found then
   return jsonb_build_object(
     ''adjustment_id'',v_existing_adjustment.id,
     ''refund_type'',v_existing_adjustment.adjustment_type,
     ''amount_mzn'',v_existing_adjustment.amount_mzn,
     ''credits_refunded'',coalesce(v_existing_adjustment.credits,0),
     ''external_reference'',v_existing_adjustment.external_refund_reference,
     ''already_refunded'',true
   );
 end if;';
  v_rewritten text;
begin
  select pg_get_functiondef(
    'public.admin_cancel_partner_ad_campaign(uuid,text,text)'::regprocedure
  ) into v_definition;

  if length(v_definition)-length(replace(v_definition,v_declare_anchor,'')) <> length(v_declare_anchor)
    or length(v_definition)-length(replace(v_definition,v_guard_anchor,'')) <> length(v_guard_anchor) then
    raise exception 'F405_PARTNER_REFUND_IDEMPOTENCY_ANCHOR_MISMATCH';
  end if;

  v_rewritten:=replace(v_definition,v_declare_anchor,v_declare_replacement);
  v_rewritten:=replace(v_rewritten,v_guard_anchor,v_guard_replacement);
  if position('already_refunded' in v_rewritten)=0
    or position('v_existing_adjustment.adjustment_type' in v_rewritten)=0 then
    raise exception 'F405_PARTNER_REFUND_IDEMPOTENCY_REWRITE_INCOMPLETE';
  end if;
  execute v_rewritten;
end
$migration$;

revoke all on function public.admin_cancel_partner_ad_campaign(uuid,text,text) from public,anon;
grant execute on function public.admin_cancel_partner_ad_campaign(uuid,text,text) to authenticated;
