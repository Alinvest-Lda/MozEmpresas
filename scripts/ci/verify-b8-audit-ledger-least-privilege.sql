\set ON_ERROR_STOP on
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',false);

do $audit_grants$
begin
  if not has_table_privilege('authenticated','public.access_audit_log','INSERT')
     or not has_table_privilege('authenticated','public.access_audit_log','SELECT')
     or has_table_privilege('authenticated','public.access_audit_log','UPDATE')
     or has_table_privilege('authenticated','public.access_audit_log','DELETE') then
    raise exception 'ASSERTION_FAILED: access audit grants do not preserve append/read only';
  end if;

  if not has_table_privilege('authenticated','public.audit_logs','SELECT')
     or has_table_privilege('authenticated','public.audit_logs','INSERT')
     or has_table_privilege('authenticated','public.audit_logs','UPDATE')
     or has_table_privilege('authenticated','public.audit_logs','DELETE') then
    raise exception 'ASSERTION_FAILED: general audit log remains directly mutable';
  end if;

  if not has_table_privilege('authenticated','public.partner_relationship_audit','SELECT')
     or has_table_privilege('authenticated','public.partner_relationship_audit','INSERT')
     or has_table_privilege('authenticated','public.partner_relationship_audit','UPDATE')
     or has_table_privilege('authenticated','public.partner_relationship_audit','DELETE')
     or has_table_privilege('authenticated','public.partner_relationship_audit','TRUNCATE')
     or has_table_privilege('authenticated','public.partner_relationship_audit','TRIGGER')
     or has_table_privilege('authenticated','public.partner_relationship_audit','REFERENCES') then
    raise exception 'ASSERTION_FAILED: partner relationship audit ledger retains mutation privileges';
  end if;
end
$audit_grants$;

-- Existing access audit insert workflow remains available under its RLS check.
insert into public.access_audit_log(business_id,actor_user_id,action)
values('50000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000001','NEW');
reset role;
