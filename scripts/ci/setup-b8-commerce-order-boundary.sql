\set ON_ERROR_STOP on
do $$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $$;
create schema if not exists auth;
create or replace function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;

create table public.businesses (
  id uuid primary key, owner_id uuid not null, archived_at timestamptz
);
create table public.business_members (
  business_id uuid not null, user_id uuid not null, role text not null
);
create table public.listings (
  id uuid primary key, status text not null, owner_id uuid not null,
  currency text, price numeric, business_id uuid, title text, type text
);
create table public.commerce_orders (
  id uuid primary key default gen_random_uuid(),
  buyer_user_id uuid not null, buyer_business_id uuid, status text not null,
  currency text not null, subtotal numeric not null, total numeric not null,
  notes text, created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(), payment_status text not null default 'NOT_REQUIRED',
  payment_reference text, paid_at timestamptz, fulfillment_status text not null default 'NOT_STARTED',
  service_started_at timestamptz, completed_at timestamptz
);
create table public.commerce_order_items (
  order_id uuid not null, listing_id uuid not null, seller_business_id uuid,
  title text, type text, quantity numeric, unit_price numeric, currency text,
  line_total numeric, metadata jsonb
);
create table public.commerce_order_events (
  order_id uuid, actor_user_id uuid, event_type text, to_status text,
  from_status text, note text, metadata jsonb
);
create or replace function public.create_commerce_order(p_listing_id uuid,p_buyer_business_id uuid default null,p_quantity numeric default 1,p_notes text default null) returns uuid
language sql as $$ select gen_random_uuid() $$;
create or replace function public.transition_commerce_order(p_order_id uuid,p_new_status text,p_note text default null) returns jsonb
language sql as $$ select '{}'::jsonb $$;
create or replace function public.update_commerce_order_progress(p_order_id uuid,p_payment_status text,p_fulfillment_status text,p_payment_reference text default null) returns void
language sql as $$ select $$;

grant usage on schema public to authenticated;
grant select,insert,update,delete on public.businesses,public.business_members,public.listings,
  public.commerce_orders,public.commerce_order_items,public.commerce_order_events to authenticated;
grant execute on function public.create_commerce_order(uuid,uuid,numeric,text),
  public.transition_commerce_order(uuid,text,text),
  public.update_commerce_order_progress(uuid,text,text,text) to authenticated;

insert into public.businesses(id,owner_id) values
('00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000002');
insert into public.listings(id,status,owner_id,currency,price,business_id,title,type) values
('10000000-0000-4000-8000-000000000001','PUBLISHED',
 '00000000-0000-4000-8000-000000000002','MZN',100,
 '00000000-0000-4000-8000-000000000002','Serviço de teste','SERVICE');
