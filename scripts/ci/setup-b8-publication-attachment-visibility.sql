\set ON_ERROR_STOP on
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;
create schema if not exists auth;
create or replace function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
create or replace function public.current_partner_account_id() returns uuid
language sql stable
as $$ select nullif(current_setting('test.partner_account_id', true), '')::uuid $$;
create or replace function public.current_partner_opportunity_role() returns text
language sql stable
as $$ select nullif(current_setting('test.partner_role', true), '') $$;
create or replace function public.is_super_admin() returns boolean
language sql stable
as $$ select coalesce(current_setting('test.is_super_admin', true),'false')='true' $$;
grant usage on schema auth to anon,authenticated;
grant execute on function auth.uid() to anon,authenticated;
grant execute on function public.current_partner_account_id() to authenticated;
grant execute on function public.current_partner_opportunity_role() to authenticated;
grant execute on function public.is_super_admin() to authenticated;

create table public.opportunities(
  id uuid primary key,
  owner_id uuid not null,
  partner_account_id uuid,
  status text not null
);
create table public.publication_attachments(
  id uuid primary key default gen_random_uuid(),
  resource_type text not null,
  resource_id uuid not null,
  storage_path text not null,
  file_name text not null,
  mime_type text not null,
  size_bytes bigint not null,
  kind text not null
);
alter table public.publication_attachments enable row level security;
grant select on public.opportunities to anon,authenticated;
grant all on public.publication_attachments to anon,authenticated;

create policy "owners can add publication attachments"
  on public.publication_attachments for insert to authenticated
  with check (
    resource_type='OPPORTUNITY'
    and exists(select 1 from public.opportunities o where o.id=resource_id and o.owner_id=(select auth.uid()))
  );
create policy "owners can delete publication attachments"
  on public.publication_attachments for delete to authenticated
  using (
    resource_type='OPPORTUNITY'
    and exists(select 1 from public.opportunities o where o.id=resource_id and o.owner_id=(select auth.uid()))
  );
create policy "publication attachments are publicly readable"
  on public.publication_attachments for select
  using(true);

insert into public.opportunities(id,owner_id,partner_account_id,status) values
 ('60000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002',null,'PUBLISHED'),
 ('60000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000001',null,'DRAFT'),
 ('60000000-0000-4000-8000-000000000003','00000000-0000-4000-8000-000000000002','50000000-0000-4000-8000-000000000001','DRAFT');
insert into public.publication_attachments(resource_type,resource_id,storage_path,file_name,mime_type,size_bytes,kind) values
 ('OPPORTUNITY','60000000-0000-4000-8000-000000000001','published/a.pdf','a.pdf','application/pdf',100,'DOCUMENT'),
 ('OPPORTUNITY','60000000-0000-4000-8000-000000000002','owner-draft/b.pdf','b.pdf','application/pdf',100,'DOCUMENT'),
 ('OPPORTUNITY','60000000-0000-4000-8000-000000000003','partner-draft/c.pdf','c.pdf','application/pdf',100,'DOCUMENT');
