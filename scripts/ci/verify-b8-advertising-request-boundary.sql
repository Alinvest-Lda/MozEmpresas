\set ON_ERROR_STOP on
set role anon;
do $$
begin
  begin
    insert into public.advertising_requests(company_name,contact_name,email)
    values('Teste','Visitante','teste@example.com');
    raise exception 'ASSERTION_FAILED: anonymous direct insert was accepted';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

set role authenticated;
do $$
begin
  begin
    insert into public.advertising_requests(company_name,contact_name,email)
    values('Teste','Utilizador','teste@example.com');
    raise exception 'ASSERTION_FAILED: authenticated direct insert was accepted';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

set role service_role;
insert into public.advertising_requests(company_name,contact_name,email)
values('Teste','Endpoint','endpoint@example.com');
do $$
begin
  if (select count(*) from public.advertising_requests) <> 1 then
    raise exception 'ASSERTION_FAILED: service role could not insert request';
  end if;
end $$;
reset role;
