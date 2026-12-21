-- Verify F3.71 audit integrity, least privilege, constraints and immutability.
do $privileges$
begin
  if not (select relrowsecurity from pg_class where oid='public.partner_document_access_audit'::regclass) then
    raise exception 'RLS is not enabled';
  end if;
  if exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='partner_document_access_audit'
  ) then raise exception 'Unexpected client policy on private audit table'; end if;

  if has_table_privilege('anon','public.partner_document_access_audit','SELECT')
    or has_table_privilege('anon','public.partner_document_access_audit','INSERT')
    or has_table_privilege('anon','public.partner_document_access_audit','UPDATE')
    or has_table_privilege('anon','public.partner_document_access_audit','DELETE')
    or has_table_privilege('authenticated','public.partner_document_access_audit','SELECT')
    or has_table_privilege('authenticated','public.partner_document_access_audit','INSERT')
    or has_table_privilege('authenticated','public.partner_document_access_audit','UPDATE')
    or has_table_privilege('authenticated','public.partner_document_access_audit','DELETE') then
    raise exception 'Client role has direct access to the audit table';
  end if;
  if not has_table_privilege('service_role','public.partner_document_access_audit','INSERT') then
    raise exception 'service_role cannot append audit events';
  end if;
  if not has_sequence_privilege('service_role','public.partner_document_access_audit_id_seq','USAGE') then
    raise exception 'service_role cannot allocate audit identity';
  end if;
end
$privileges$;

set role service_role;
insert into public.partner_document_access_audit
  (account_id,document_id,actor_user_id,event_type,expires_in_seconds)
values
  ('10000000-0000-4000-8000-000000000001',
   '30000000-0000-4000-8000-000000000001',
   '20000000-0000-4000-8000-000000000001',
   'SIGNED_URL_ISSUED',120);
reset role;

do $immutability$
begin
  if (select count(*) from public.partner_document_access_audit) <> 1 then
    raise exception 'Expected exactly one appended audit event';
  end if;

  begin
    update public.partner_document_access_audit set expires_in_seconds=60;
    raise exception 'UPDATE unexpectedly succeeded';
  exception when others then
    if sqlerrm <> 'PARTNER_DOCUMENT_ACCESS_AUDIT_IMMUTABLE' then raise; end if;
  end;

  begin
    delete from public.partner_document_access_audit;
    raise exception 'DELETE unexpectedly succeeded';
  exception when others then
    if sqlerrm <> 'PARTNER_DOCUMENT_ACCESS_AUDIT_IMMUTABLE' then raise; end if;
  end;

  if (select count(*) from public.partner_document_access_audit) <> 1 then
    raise exception 'Audit row was changed or deleted';
  end if;

  begin
    insert into public.partner_document_access_audit
      (account_id,document_id,actor_user_id,event_type,expires_in_seconds)
    values
      ('10000000-0000-4000-8000-000000000001',
       '30000000-0000-4000-8000-000000000001',
       '20000000-0000-4000-8000-000000000001',
       'SIGNED_URL_ISSUED',0);
    raise exception 'Invalid expiry unexpectedly succeeded';
  exception when check_violation then
    null;
  end;
end
$immutability$;
