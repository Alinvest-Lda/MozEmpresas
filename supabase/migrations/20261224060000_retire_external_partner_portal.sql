-- Retire external Partner SaaS access while preserving institutional records.
begin;

-- Stop pending invitations from being claimed after the retirement.
update private.partner_access_grants
set status = 'REVOKED'
where status = 'PENDING';

-- Disable portal capability without suspending or deleting partner entities.
select set_config(
  'app.partner_change_reason',
  'Descontinuação do portal externo; gestão transferida para a administração interna do MozEmpresas',
  true
);
update public.partner_accounts
set portal_enabled = false
where portal_enabled = true;

-- Revoke every active external membership and invalidate existing sessions.
update public.partner_account_members
set active = false,
    updated_at = now()
where active = true;

delete from auth.sessions s
using public.profiles p
where p.id = s.user_id
  and p.user_type = 'parceiro';

-- Invitation creation, validation and claiming are no longer application capabilities.
revoke all on function public.partner_access_create(text, text, timestamptz, uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.partner_access_validate(text)
  from public, anon, authenticated, service_role;
revoke all on function public.partner_access_claim(text, uuid)
  from public, anon, authenticated, service_role;

commit;
