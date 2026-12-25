-- Close remaining direct service-role mutation paths on append-only audit history.
-- INSERT and SELECT remain available for legitimate event recording and review.
revoke update, delete, truncate on table
  public.partner_relationship_action_history,
  public.access_audit_log
from service_role;

-- Keep the access audit log append-only even if another privileged role is granted
-- row-level mutation rights in the future. INSERT remains unaffected.
create or replace function public.prevent_access_audit_log_mutation()
returns trigger
language plpgsql
set search_path = pg_catalog, public, pg_temp
as $function$
begin
  raise exception 'ACCESS_AUDIT_LOG_IMMUTABLE' using errcode = '23514';
end;
$function$;

revoke all on function public.prevent_access_audit_log_mutation() from public, anon, authenticated, service_role;

drop trigger if exists access_audit_log_immutable on public.access_audit_log;
create trigger access_audit_log_immutable
before update or delete on public.access_audit_log
for each row execute function public.prevent_access_audit_log_mutation();
