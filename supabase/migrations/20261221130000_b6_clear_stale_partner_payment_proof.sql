-- Clear evidence from a superseded payment attempt before reusing its campaign order.
-- A proof belongs to one bank-transfer attempt, not to the campaign forever.
do $migration$
declare
  v_definition text;
  v_anchor constant text := $anchor$external_refund_reference=null,created_by=v_actor,$anchor$;
  v_replacement constant text := $replacement$external_refund_reference=null,
      proof_path=null,proof_submitted_at=null,proof_submitted_by=null,
      proof_mime_type=null,proof_size_bytes=null,
      created_by=v_actor,$replacement$;
  v_rewritten text;
begin
  select pg_get_functiondef(
    'public.admin_issue_partner_ad_payment(uuid,text,numeric)'::regprocedure
  ) into v_definition;

  if length(v_definition)-length(replace(v_definition,v_anchor,'')) <> length(v_anchor) then
    raise exception 'B6.4_STALE_PROOF_RESET_ANCHOR_MISMATCH';
  end if;

  v_rewritten:=replace(v_definition,v_anchor,v_replacement);
  execute v_rewritten;
end
$migration$;

revoke all on function public.admin_issue_partner_ad_payment(uuid,text,numeric) from public,anon;
grant execute on function public.admin_issue_partner_ad_payment(uuid,text,numeric) to authenticated;
