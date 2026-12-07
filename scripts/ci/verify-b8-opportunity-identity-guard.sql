\set ON_ERROR_STOP on
set role authenticated;
update public.opportunities set title='Título actualizado',status='CLOSED'
where id='30000000-0000-4000-8000-000000000001';
do $$
begin
  begin
    update public.opportunities
    set owner_id='00000000-0000-4000-8000-000000000002'
    where id='30000000-0000-4000-8000-000000000001';
    raise exception 'ASSERTION_FAILED: opportunity owner reassignment was accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.opportunities
    set partner_account_id='40000000-0000-4000-8000-000000000002'
    where id='30000000-0000-4000-8000-000000000001';
    raise exception 'ASSERTION_FAILED: opportunity tenant reassignment was accepted';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
do $$
begin
  if not exists(select 1 from public.opportunities
    where id='30000000-0000-4000-8000-000000000001'
      and title='Título actualizado' and status='CLOSED'
      and owner_id='00000000-0000-4000-8000-000000000001'
      and partner_account_id='40000000-0000-4000-8000-000000000001') then
    raise exception 'ASSERTION_FAILED: allowed content update or immutable identity check failed';
  end if;
end $$;
