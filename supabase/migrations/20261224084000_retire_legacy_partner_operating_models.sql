-- The external Partner SaaS operating models are retired.
-- Normalize historical rows to the internal managed model before narrowing the
-- constraint, preserving every partner record and its institutional history.
update public.partner_accounts
set operating_model='MANAGED'
where operating_model in ('SELF_SERVICE','HYBRID');

alter table public.partner_accounts
  alter column operating_model set default 'MANAGED';

alter table public.partner_accounts
  drop constraint if exists partner_accounts_operating_model_check;

alter table public.partner_accounts
  add constraint partner_accounts_operating_model_check
  check (operating_model in ('MANAGED','STRATEGIC'));
