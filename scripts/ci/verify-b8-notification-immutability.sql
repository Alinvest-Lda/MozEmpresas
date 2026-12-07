\set ON_ERROR_STOP on
do $$
begin
  begin
    update public.notifications set title='Conteúdo forjado'
    where id='20000000-0000-4000-8000-000000000001';
    raise exception 'ASSERTION_FAILED: notification content was mutable';
  exception when insufficient_privilege then null;
  end;
end $$;

update public.notifications set read_at=now()
where id='20000000-0000-4000-8000-000000000001';
do $$
begin
  if not exists (
    select 1 from public.notifications
    where id='20000000-0000-4000-8000-000000000001'
      and title='Novo pedido' and read_at is not null
  ) then
    raise exception 'ASSERTION_FAILED: read acknowledgement did not persist';
  end if;
end $$;

do $$
begin
  begin
    update public.notifications set read_at=null
    where id='20000000-0000-4000-8000-000000000001';
    raise exception 'ASSERTION_FAILED: read acknowledgement was reversible';
  exception when insufficient_privilege then null;
  end;
end $$;
