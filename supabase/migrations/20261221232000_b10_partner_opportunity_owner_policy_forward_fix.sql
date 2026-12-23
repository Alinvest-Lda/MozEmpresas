-- Forward correction for production: the historical owner-only migration predates
-- the active remote ledger and therefore cannot be replayed in order. Replace
-- the live broad partner-manager policies with owner-only read/create access.
-- Status changes remain available only through the owner-checked atomic RPCs.

drop policy if exists "opportunities readable by authenticated users and partner accou" on public.opportunities;
drop policy if exists "opportunities readable by public or partner account" on public.opportunities;
drop policy if exists "partner opportunities owner read" on public.opportunities;

create policy "partner opportunities owner read"
on public.opportunities for select to authenticated
using (
  status = 'PUBLISHED'
  or owner_id = (select auth.uid())
  or (
    partner_account_id = public.current_partner_account_id()
    and public.current_partner_opportunity_role() = 'owner'
  )
);

drop policy if exists "partner account managers manage opportunities" on public.opportunities;
drop policy if exists "partner owners create opportunities" on public.opportunities;
create policy "partner owners create opportunities"
on public.opportunities for insert to authenticated
with check (
  partner_account_id = public.current_partner_account_id()
  and public.current_partner_opportunity_role() = 'owner'
);

drop policy if exists "opportunity applications readable by applicant or partner accou" on public.opportunity_applications;
drop policy if exists "partner opportunity applications owner read" on public.opportunity_applications;
create policy "partner opportunity applications owner read"
on public.opportunity_applications for select to authenticated
using (
  applicant_user_id = (select auth.uid())
  or exists (
    select 1
    from public.opportunities o
    where o.id = opportunity_applications.opportunity_id
      and o.partner_account_id = public.current_partner_account_id()
      and public.current_partner_opportunity_role() = 'owner'
  )
);

drop policy if exists "partner managers update opportunity applications" on public.opportunity_applications;
