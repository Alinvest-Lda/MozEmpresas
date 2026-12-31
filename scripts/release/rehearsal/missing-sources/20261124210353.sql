create table public.mpesa_sandbox_test_runs(id uuid primary key default gen_random_uuid());
alter table public.mpesa_sandbox_test_runs enable row level security;
revoke all on public.mpesa_sandbox_test_runs from anon,authenticated;
