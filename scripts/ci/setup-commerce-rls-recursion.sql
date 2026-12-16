do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;
create extension if not exists pgcrypto;
create schema if not exists auth;
create schema if not exists private;
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create table public.businesses(id uuid primary key,owner_id uuid not null,archived_at timestamptz);
create table public.business_members(business_id uuid not null,user_id uuid not null,role text not null,primary key(business_id,user_id));
create table public.commerce_orders(id uuid primary key,buyer_user_id uuid not null,buyer_business_id uuid,status text not null);
create table public.commerce_order_items(id uuid primary key default gen_random_uuid(),order_id uuid not null references public.commerce_orders(id),seller_business_id uuid not null);
create table public.commerce_order_events(id uuid primary key default gen_random_uuid(),order_id uuid not null references public.commerce_orders(id),actor_user_id uuid);
alter table public.commerce_orders enable row level security;
alter table public.commerce_order_items enable row level security;
alter table public.commerce_order_events enable row level security;
grant usage on schema public,auth to authenticated,anon;
grant execute on function auth.uid() to authenticated,anon;
grant usage on schema private to authenticated;
grant select,insert,update on public.commerce_orders to authenticated;
grant select,insert on public.commerce_order_items to authenticated;
grant select,insert on public.commerce_order_events to authenticated;
grant select on public.businesses,public.business_members to authenticated;

create policy commerce_orders_buyer_read on public.commerce_orders for select to authenticated
using (buyer_user_id=(select auth.uid()) or exists(select 1 from public.businesses b where b.id=commerce_orders.buyer_business_id and b.archived_at is null and (b.owner_id=(select auth.uid()) or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator')))));
create policy commerce_orders_sellers_read on public.commerce_orders for select to authenticated
using (exists(select 1 from public.commerce_order_items oi join public.businesses b on b.id=oi.seller_business_id where oi.order_id=commerce_orders.id and (b.owner_id=(select auth.uid()) or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid())))));
create policy commerce_orders_sellers_update on public.commerce_orders for update to authenticated
using (exists(select 1 from public.commerce_order_items oi join public.businesses b on b.id=oi.seller_business_id where oi.order_id=commerce_orders.id and (b.owner_id=(select auth.uid()) or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator')))))
with check (status in ('INTERESTED','CONTACTED','NEGOTIATING','AGREED','COMPLETED','CANCELLED'));
create policy commerce_orders_buyer_insert on public.commerce_orders for insert to authenticated
with check (buyer_user_id=(select auth.uid()));
create policy commerce_orders_buyer_update on public.commerce_orders for update to authenticated
using (buyer_user_id=(select auth.uid())) with check (buyer_user_id=(select auth.uid()));

create policy commerce_order_items_buyer_read on public.commerce_order_items for select to authenticated
using (exists(select 1 from public.commerce_orders o where o.id=commerce_order_items.order_id and o.buyer_user_id=(select auth.uid())));
create policy commerce_order_items_buyer_insert on public.commerce_order_items for insert to authenticated
with check (exists(select 1 from public.commerce_orders o where o.id=commerce_order_items.order_id and o.buyer_user_id=(select auth.uid())));
create policy commerce_order_items_seller_read on public.commerce_order_items for select to authenticated
using (exists(select 1 from public.businesses b where b.id=commerce_order_items.seller_business_id and (b.owner_id=(select auth.uid()) or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid())))));

create policy commerce_order_events_participants_read on public.commerce_order_events for select to authenticated
using (exists(select 1 from public.commerce_orders o where o.id=commerce_order_events.order_id and o.buyer_user_id=(select auth.uid())) or exists(select 1 from public.commerce_order_items oi join public.businesses b on b.id=oi.seller_business_id where oi.order_id=commerce_order_events.order_id and (b.owner_id=(select auth.uid()) or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid())))));
create policy commerce_order_events_participants_insert on public.commerce_order_events for insert to authenticated
with check (actor_user_id=(select auth.uid()) and exists(select 1 from public.commerce_orders o where o.id=commerce_order_events.order_id and (o.buyer_user_id=(select auth.uid()) or exists(select 1 from public.commerce_order_items oi join public.businesses b on b.id=oi.seller_business_id where oi.order_id=o.id and (b.owner_id=(select auth.uid()) or exists(select 1 from public.business_members bm where bm.business_id=b.id and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator')))))));
insert into public.businesses(id,owner_id,archived_at) values
 ('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002',null);
insert into public.commerce_orders(id,buyer_user_id,buyer_business_id,status) values
 ('50000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001',null,'INTERESTED');
insert into public.commerce_order_items(order_id,seller_business_id) values
 ('50000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002');
insert into public.commerce_order_events(order_id,actor_user_id) values
 ('50000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001');
