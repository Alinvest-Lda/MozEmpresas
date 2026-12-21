-- Restrict partner invitation claims to authenticated invitees.
-- The claim routine validates auth.uid() against the supplied user id and invite email.
revoke all on function public.partner_access_claim(text, uuid) from public, anon;
grant execute on function public.partner_access_claim(text, uuid) to authenticated;
