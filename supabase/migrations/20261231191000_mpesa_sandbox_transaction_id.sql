-- Store the C2B output_TransactionID for exact Query Transaction Status lookups.
alter table public.mpesa_sandbox_test_runs
  add column if not exists provider_transaction_id text;
