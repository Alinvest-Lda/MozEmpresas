\set ON_ERROR_STOP on
do $$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $$;
create table public.notifications (
  id uuid primary key,
  user_id uuid not null,
  type text not null,
  title text not null,
  body text,
  resource_type text,
  resource_id uuid,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
grant update on public.notifications to authenticated;
insert into public.notifications(id,user_id,type,title,body,resource_type,resource_id)
values ('20000000-0000-4000-8000-000000000001',
        '00000000-0000-4000-8000-000000000001',
        'ORDER','Novo pedido','Mensagem original','ORDER',
        '10000000-0000-4000-8000-000000000001');
