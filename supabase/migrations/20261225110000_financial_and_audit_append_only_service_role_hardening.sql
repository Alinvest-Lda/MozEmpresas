-- Restrict direct service-role mutation of append-only audit and adjustment history.
revoke update, delete, truncate on table
  public.account_admin_audit_log,
  public.business_admin_audit_log,
  public.credit_wallet_adjustment_events,
  public.financial_audit_issue_action_history,
  public.partner_documents,
  public.partner_operational_audit,
  public.partner_relationship_audit,
  public.platform_staff_audit_log
from service_role;

create or replace function public.prevent_credit_wallet_adjustment_event_mutation()
returns trigger
language plpgsql
set search_path = pg_catalog, public, pg_temp
as $function$
begin
  raise exception 'CREDIT_WALLET_ADJUSTMENT_EVENT_IMMUTABLE' using errcode = '23514';
end;
$function$;

revoke all on function public.prevent_credit_wallet_adjustment_event_mutation() from public, anon, authenticated, service_role;

drop trigger if exists credit_wallet_adjustment_events_immutable on public.credit_wallet_adjustment_events;
create trigger credit_wallet_adjustment_events_immutable
before update or delete on public.credit_wallet_adjustment_events
for each row execute function public.prevent_credit_wallet_adjustment_event_mutation();
