-- Keep the credit transaction ledger append-only for API/service roles.
create or replace function public.prevent_credit_transaction_mutation()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
begin
  raise exception 'CREDIT_LEDGER_IMMUTABLE';
end;
$function$;

revoke all on function public.prevent_credit_transaction_mutation() from public, anon, authenticated, service_role;

drop trigger if exists credit_transactions_immutable on public.credit_transactions;
create trigger credit_transactions_immutable
before update or delete on public.credit_transactions
for each row
execute function public.prevent_credit_transaction_mutation();

revoke update, delete, truncate on table public.credit_transactions from service_role;
