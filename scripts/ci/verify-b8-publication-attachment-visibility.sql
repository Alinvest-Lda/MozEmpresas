\set ON_ERROR_STOP on

set role anon;
do $anon$
begin
  if (select count(*) from public.publication_attachments) <> 1 then
    raise exception 'ASSERTION_FAILED: anonymous user can read unpublished opportunity attachments';
  end if;
  if has_table_privilege('anon','public.publication_attachments','INSERT')
     or has_table_privilege('anon','public.publication_attachments','UPDATE')
     or has_table_privilege('anon','public.publication_attachments','DELETE') then
    raise exception 'ASSERTION_FAILED: anonymous publication attachment DML grants remain';
  end if;
end
$anon$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',false);
do $owner$
begin
  if (select count(*) from public.publication_attachments) <> 2 then
    raise exception 'ASSERTION_FAILED: opportunity owner cannot read own draft attachment';
  end if;
  if has_table_privilege('authenticated','public.publication_attachments','UPDATE') then
    raise exception 'ASSERTION_FAILED: publication attachment UPDATE grant remains';
  end if;
end
$owner$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000003',false);
select set_config('test.partner_account_id','50000000-0000-4000-8000-000000000001',false);
select set_config('test.partner_role','manager',false);
do $partner$
begin
  if (select count(*) from public.publication_attachments) <> 2 then
    raise exception 'ASSERTION_FAILED: partner manager cannot read own draft attachment';
  end if;
end
$partner$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000004',false);
select set_config('test.is_super_admin','true',false);
do $admin$
begin
  if (select count(*) from public.publication_attachments) <> 3 then
    raise exception 'ASSERTION_FAILED: Super Admin cannot inspect unpublished opportunity attachments';
  end if;
end
$admin$;
reset role;
