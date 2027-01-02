-- Restrict partner invitation claims to authenticated invitees.
-- The claim routine validates auth.uid() against the supplied user id and invite email.
-- Nothing to restrict when the external partner portal is already retired.
do $migration$
begin
  if to_regprocedure('public.partner_access_claim(text,uuid)') is null then return; end if;
  revoke all on function public.partner_access_claim(text, uuid) from public, anon;
  grant execute on function public.partner_access_claim(text, uuid) to authenticated;
end
$migration$;
