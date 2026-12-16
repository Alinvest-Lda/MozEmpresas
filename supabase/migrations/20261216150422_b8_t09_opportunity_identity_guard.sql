-- B8-T09: partner-account opportunity managers may edit the opportunity
-- content and status, but must not reassign its author or tenant identity.
create or replace function public.guard_opportunity_identity_b8_t09()
returns trigger
language plpgsql
set search_path = pg_catalog, public, pg_temp
as $function$
begin
  if new.id is distinct from old.id
     or new.owner_id is distinct from old.owner_id
     or new.partner_account_id is distinct from old.partner_account_id
     or new.created_at is distinct from old.created_at then
    raise exception 'OPPORTUNITY_IDENTITY_IMMUTABLE' using errcode='42501';
  end if;
  return new;
end;
$function$;

revoke all on function public.guard_opportunity_identity_b8_t09() from public, anon, authenticated, service_role;
drop trigger if exists guard_opportunity_identity_b8_t09 on public.opportunities;
create trigger guard_opportunity_identity_b8_t09
before update on public.opportunities
for each row execute function public.guard_opportunity_identity_b8_t09();
