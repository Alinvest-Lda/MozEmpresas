\set ON_ERROR_STOP on
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;

create schema if not exists auth;
create schema if not exists storage;
create or replace function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
create or replace function storage.foldername(name text) returns text[]
language sql immutable
as $$ select string_to_array(name, '/') $$;
grant usage on schema auth, storage to authenticated;
grant execute on function auth.uid() to authenticated;
grant execute on function storage.foldername(text) to authenticated;

create table storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text not null,
  name text not null,
  owner uuid
);
create table public.credit_purchase_requests (
  id uuid primary key default gen_random_uuid(),
  requester_user_id uuid not null,
  proof_path text
);
alter table storage.objects enable row level security;
alter table public.credit_purchase_requests enable row level security;
grant select, delete on storage.objects to authenticated;
grant select on public.credit_purchase_requests to authenticated;

create policy "payment proofs user read"
  on storage.objects for select to authenticated
  using (bucket_id='payment-proofs' and (storage.foldername(name))[1]=(select auth.uid())::text);
create policy "credit purchase authorized read"
  on public.credit_purchase_requests for select to authenticated
  using (requester_user_id=(select auth.uid()));

insert into storage.objects(bucket_id,name,owner) values
 ('payment-proofs','00000000-0000-4000-8000-000000000001/orphan.pdf','00000000-0000-4000-8000-000000000001'),
 ('payment-proofs','00000000-0000-4000-8000-000000000001/linked.pdf','00000000-0000-4000-8000-000000000001'),
 ('payment-proofs','00000000-0000-4000-8000-000000000002/other.pdf','00000000-0000-4000-8000-000000000002');
insert into public.credit_purchase_requests(requester_user_id,proof_path) values
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000001/linked.pdf');
