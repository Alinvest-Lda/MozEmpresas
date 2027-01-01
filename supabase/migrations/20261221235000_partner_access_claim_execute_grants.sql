-- Restrict partner invitation claims to authenticated invitees when the legacy
-- claim routine exists. The external partner portal and its invitation-claim
-- endpoint were retired; production/rehearsal schemas may therefore omit it.
do $migration$
begin
  if to_regprocedure('public.partner_access_claim(text,uuid)') is not null then
    revoke all on function public.partner_access_claim(text, uuid) from public, anon;
    grant execute on function public.partner_access_claim(text, uuid) to authenticated;
  else
    raise notice 'PARTNER_ACCESS_CLAIM_SKIPPED_RETIRED_PORTAL';
  end if;
end
$migration$;
