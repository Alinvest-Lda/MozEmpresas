-- B8-T09: align direct table grants with the operations actually used by
-- the application, and prevent draft listing attachment metadata from being
-- exposed through the public catalogue.

-- Remove broad/default table grants before restoring the minimum application
-- permissions. service_role is deliberately retained for trusted server code.
revoke all privileges on table
  public.listing_attachments,
  public.business_portfolio_media,
  public.commerce_orders,
  public.business_buyer_interests,
  public.credit_purchase_requests,
  public.notifications,
  public.user_payment_settings
from public, anon, authenticated;

grant select on public.listing_attachments to anon;
grant select, insert, delete on public.listing_attachments to authenticated;

grant select on public.business_portfolio_media to anon;
grant select, insert, update, delete on public.business_portfolio_media to authenticated;

grant select, insert, update on public.commerce_orders to authenticated;
grant select, insert, delete on public.business_buyer_interests to authenticated;
grant select, insert on public.credit_purchase_requests to authenticated;
grant select, insert, update on public.notifications to authenticated;
grant select, insert, update on public.user_payment_settings to authenticated;

-- Public listing attachment metadata must follow listing publication state.
-- Owners and managers can still inspect their own draft attachments.
drop policy if exists "listing attachments are publicly readable" on public.listing_attachments;
drop policy if exists "listing attachments published public read" on public.listing_attachments;
create policy "listing attachments published public read"
  on public.listing_attachments
  for select
  to anon, authenticated
  using (
    exists (
      select 1
      from public.listings l
      where l.id = listing_attachments.listing_id
        and l.status::text = 'PUBLISHED'
    )
  );

drop policy if exists "listing attachments owner manager private read" on public.listing_attachments;
create policy "listing attachments owner manager private read"
  on public.listing_attachments
  for select
  to authenticated
  using (
    exists (
      select 1
      from public.listings l
      where l.id = listing_attachments.listing_id
        and (
          l.owner_id = (select auth.uid())
          or exists (
            select 1
            from public.business_members bm
            where bm.business_id = l.business_id
              and bm.user_id = (select auth.uid())
              and bm.role in ('owner', 'admin', 'operator')
          )
        )
    )
  );

-- The payer's M-Pesa number is private account data. Keep the row scoped to
-- auth.uid(), freeze identity/creation time and set update time in the DB.
alter table public.user_payment_settings enable row level security;

drop policy if exists user_payment_settings_select_own on public.user_payment_settings;
create policy user_payment_settings_select_own
  on public.user_payment_settings
  for select
  to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists user_payment_settings_insert_own on public.user_payment_settings;
create policy user_payment_settings_insert_own
  on public.user_payment_settings
  for insert
  to authenticated
  with check ((select auth.uid()) = user_id);

drop policy if exists user_payment_settings_update_own on public.user_payment_settings;
create policy user_payment_settings_update_own
  on public.user_payment_settings
  for update
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create or replace function public.guard_user_payment_settings_b8_t09()
returns trigger
language plpgsql
set search_path = pg_catalog, public, auth, pg_temp
as $$
begin
  if tg_op = 'INSERT' then
    if new.user_id is distinct from auth.uid() then
      raise exception 'PAYMENT_SETTINGS_FORBIDDEN' using errcode = '42501';
    end if;
    new.created_at := transaction_timestamp();
    new.updated_at := transaction_timestamp();
    return new;
  end if;

  if new.user_id is distinct from old.user_id then
    raise exception 'PAYMENT_SETTINGS_IDENTITY_IMMUTABLE' using errcode = '42501';
  end if;

  -- Preserve the original creation timestamp even for INSERT ... ON CONFLICT
  -- DO UPDATE (the BEFORE INSERT trigger has already populated NEW.created_at).
  new.created_at := old.created_at;
  new.updated_at := transaction_timestamp();
  return new;
end;
$$;

revoke all on function public.guard_user_payment_settings_b8_t09() from public, anon, authenticated, service_role;

drop trigger if exists guard_user_payment_settings_b8_t09 on public.user_payment_settings;
create trigger guard_user_payment_settings_b8_t09
  before insert or update on public.user_payment_settings
  for each row execute function public.guard_user_payment_settings_b8_t09();
