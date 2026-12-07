\set ON_ERROR_STOP on

-- Public can read only attachments for published listings.
set role anon;
do $anon_checks$
begin
  if not has_table_privilege('anon','public.listing_attachments','SELECT')
     or has_table_privilege('anon','public.listing_attachments','INSERT')
     or has_table_privilege('anon','public.listing_attachments','UPDATE')
     or has_table_privilege('anon','public.listing_attachments','DELETE') then
    raise exception 'ASSERTION_FAILED: anonymous listing attachment grants are too broad';
  end if;
end
$anon_checks$;
do $anon_rows$
begin
  if (select count(*) from public.listing_attachments) <> 1 then
    raise exception 'ASSERTION_FAILED: anonymous user can read unpublished listing attachments';
  end if;
end
$anon_rows$;
reset role;

-- The listing owner and business operator can inspect their own draft attachment.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',false);
do $owner_checks$
begin
  if (select count(*) from public.listing_attachments) <> 2 then
    raise exception 'ASSERTION_FAILED: owner cannot read own draft attachment or can read another tenant';
  end if;
  if has_table_privilege('authenticated','public.listing_attachments','UPDATE') then
    raise exception 'ASSERTION_FAILED: attachment metadata UPDATE grant remains';
  end if;
end
$owner_checks$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000003',false);
do $manager_checks$
begin
  if (select count(*) from public.listing_attachments) <> 2 then
    raise exception 'ASSERTION_FAILED: business operator cannot read managed draft attachment';
  end if;
end
$manager_checks$;
reset role;

-- The payer may maintain only their own MSISDN. Identity and creation time are
-- immutable, timestamps are server-controlled, and table-level bypass grants
-- are removed.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',false);
insert into public.user_payment_settings(user_id,mpesa_msisdn,created_at,updated_at)
values('00000000-0000-4000-8000-000000000001','258841234567','2000-01-01','2000-01-01');

do $payment_grants$
begin
  if has_table_privilege('authenticated','public.user_payment_settings','DELETE')
     or has_table_privilege('authenticated','public.user_payment_settings','TRUNCATE')
     or has_table_privilege('authenticated','public.user_payment_settings','TRIGGER')
     or has_table_privilege('authenticated','public.user_payment_settings','REFERENCES') then
    raise exception 'ASSERTION_FAILED: payment settings has dangerous table grants';
  end if;
  if (select created_at from public.user_payment_settings where user_id='00000000-0000-4000-8000-000000000001') <> (select updated_at from public.user_payment_settings where user_id='00000000-0000-4000-8000-000000000001') then
    raise exception 'ASSERTION_FAILED: insert timestamps were not server-controlled';
  end if;
  begin
    update public.user_payment_settings
      set user_id='00000000-0000-4000-8000-000000000002'
      where user_id='00000000-0000-4000-8000-000000000001';
    raise exception 'ASSERTION_FAILED: payment settings user identity was mutable';
  exception when insufficient_privilege then null;
  end;
  update public.user_payment_settings
    set created_at='2000-01-01'
    where user_id='00000000-0000-4000-8000-000000000001';
  if (select created_at from public.user_payment_settings where user_id='00000000-0000-4000-8000-000000000001') = '2000-01-01'::timestamptz then
    raise exception 'ASSERTION_FAILED: payment settings creation time was mutable';
  end if;
end
$payment_grants$;

-- The account action uses UPSERT. Its conflict-update path must remain valid
-- even though the BEFORE INSERT trigger initially fills NEW.created_at.
insert into public.user_payment_settings(user_id,mpesa_msisdn)
values('00000000-0000-4000-8000-000000000001','258841234568')
on conflict (user_id) do update set mpesa_msisdn=excluded.mpesa_msisdn;
reset role;

-- Remaining table grants match application needs and do not expose unused
-- delete/update operations as direct table privileges.
do $least_privilege$
begin
  if has_table_privilege('authenticated','public.business_buyer_interests','UPDATE')
     or has_table_privilege('authenticated','public.commerce_orders','DELETE')
     or has_table_privilege('authenticated','public.credit_purchase_requests','DELETE')
     or has_table_privilege('authenticated','public.credit_purchase_requests','UPDATE')
     or has_table_privilege('authenticated','public.notifications','DELETE')
     or has_table_privilege('anon','public.business_portfolio_media','INSERT')
     or has_table_privilege('anon','public.business_portfolio_media','UPDATE')
     or has_table_privilege('anon','public.business_portfolio_media','DELETE') then
    raise exception 'ASSERTION_FAILED: least-privilege grants were not applied';
  end if;
end
$least_privilege$;
