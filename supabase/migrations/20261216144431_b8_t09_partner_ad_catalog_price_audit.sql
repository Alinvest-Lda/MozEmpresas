-- B8-T09: reasoned, immutable before/after audit for partner advertising credit catalogue changes.

create table if not exists public.partner_ad_catalog_price_audit (
  id bigint generated always as identity primary key,
  product_id uuid not null,
  actor_user_id uuid not null,
  before_credit_price integer,
  after_credit_price integer,
  reason text not null check (length(btrim(reason)) between 8 and 500),
  created_at timestamptz not null default now()
);

alter table public.partner_ad_catalog_price_audit enable row level security;
revoke all on public.partner_ad_catalog_price_audit from public, anon, authenticated, service_role;
grant select on public.partner_ad_catalog_price_audit to authenticated;

drop policy if exists partner_ad_catalog_price_audit_super_admin_read
  on public.partner_ad_catalog_price_audit;
create policy partner_ad_catalog_price_audit_super_admin_read
  on public.partner_ad_catalog_price_audit
  for select to authenticated
  using (exists (
    select 1 from public.platform_members pm
    where pm.user_id = (select auth.uid())
      and pm.active = true and pm.role = 'super_admin'
  ));

create or replace function public.prevent_partner_ad_catalog_price_audit_mutation()
returns trigger
language plpgsql
security invoker
set search_path = public, pg_temp
as $function$
begin
  raise exception 'PARTNER_AD_CATALOG_PRICE_AUDIT_IMMUTABLE'
    using errcode = '23514';
end;
$function$;

revoke all on function public.prevent_partner_ad_catalog_price_audit_mutation()
  from public, anon, authenticated, service_role;

drop trigger if exists partner_ad_catalog_price_audit_immutable
  on public.partner_ad_catalog_price_audit;
create trigger partner_ad_catalog_price_audit_immutable
before update or delete on public.partner_ad_catalog_price_audit
for each row execute function public.prevent_partner_ad_catalog_price_audit_mutation();

drop function if exists public.admin_update_partner_ad_product_credit_price(uuid, integer);

create or replace function public.admin_update_partner_ad_product_credit_price(
  p_product_id uuid,
  p_credit_price integer,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_before integer;
  v_reason text := nullif(btrim(p_reason), '');
begin
  if v_actor is null or not exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  ) then
    raise exception 'FORBIDDEN';
  end if;

  if p_product_id is null or (p_credit_price is not null and p_credit_price <= 0)
     or v_reason is null or length(v_reason) < 8 or length(v_reason) > 500 then
    raise exception 'INVALID_CATALOGUE_PRICE_CHANGE';
  end if;

  select credit_price into v_before
  from public.partner_ad_products
  where id = p_product_id
  for update;

  if not found then raise exception 'PARTNER_AD_PRODUCT_NOT_FOUND'; end if;
  if v_before is not distinct from p_credit_price then raise exception 'UNCHANGED'; end if;

  update public.partner_ad_products
  set credit_price = p_credit_price
  where id = p_product_id;

  insert into public.partner_ad_catalog_price_audit(
    product_id, actor_user_id, before_credit_price, after_credit_price, reason
  ) values (
    p_product_id, v_actor, v_before, p_credit_price, v_reason
  );
end;
$function$;

revoke all on function public.admin_update_partner_ad_product_credit_price(uuid, integer, text)
  from public, anon;
grant execute on function public.admin_update_partner_ad_product_credit_price(uuid, integer, text)
  to authenticated;
