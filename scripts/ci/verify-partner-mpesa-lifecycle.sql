-- End-to-end lifecycle assertions for partner M-Pesa confirmation and failure callbacks.
do $verify$
declare
  v_result jsonb;
  v_count integer;
begin
  -- A delayed confirmation callback for a failed/superseded attempt is ignored.
  insert into public.financial_documents(id,status)
  values ('10000000-0000-4000-8000-000000000001','VOID');
  insert into public.financial_payments(id,reference,method,partner_account_id,status,amount_mzn,currency,document_id)
  values ('20000000-0000-4000-8000-000000000001','PARTNER_AD:10000000-0000-4000-8000-000000000001:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    'MPESA','30000000-0000-4000-8000-000000000001','FAILED',500,'MZN','10000000-0000-4000-8000-000000000001');
  insert into public.partner_ad_campaigns(id,account_id,title,starts_at,ends_at,status)
  values ('40000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001',
    'Campaign superseded',now(),now()+interval '1 day','APPROVED');
  insert into public.partner_ad_payment_orders(id,account_id,financial_payment_id,campaign_id,amount_mzn,status)
  values ('50000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001',
    '20000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000001',500,'FAILED');

  v_result:=public.confirm_mpesa_partner_ad_payment(
    'PARTNER_AD:10000000-0000-4000-8000-000000000001:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    'provider-late-confirm',500,'MZN');
  if coalesce((v_result->>'ignored')::boolean,false) is not true
    or v_result->>'reason'<>'SUPERSEDED_OR_FAILED' then
    raise exception 'F411 delayed confirmation callback was not ignored: %',v_result;
  end if;

  v_result:=public.fail_mpesa_partner_ad_payment(
    'PARTNER_AD:10000000-0000-4000-8000-000000000001:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    'provider-late-failure',500,'MZN');
  if coalesce((v_result->>'ignored')::boolean,false) is not true
    or v_result->>'reason'<>'SUPERSEDED_OR_FAILED' then
    raise exception 'F411 delayed failure callback was not ignored: %',v_result;
  end if;

  -- A future-start campaign is paid but remains APPROVED until its window opens.
  insert into public.financial_documents(id,status)
  values ('10000000-0000-4000-8000-000000000002','PENDING');
  insert into public.financial_payments(id,reference,method,partner_account_id,status,amount_mzn,currency,document_id)
  values ('20000000-0000-4000-8000-000000000002','PARTNER_AD:10000000-0000-4000-8000-000000000002:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
    'MPESA','30000000-0000-4000-8000-000000000001','PENDING',750,'MZN','10000000-0000-4000-8000-000000000002');
  insert into public.partner_ad_campaigns(id,account_id,title,starts_at,ends_at,status)
  values ('40000000-0000-4000-8000-000000000002','30000000-0000-4000-8000-000000000001',
    'Future campaign',now()+interval '2 days',now()+interval '9 days','APPROVED');
  insert into public.partner_ad_payment_orders(id,account_id,financial_payment_id,campaign_id,amount_mzn,status)
  values ('50000000-0000-4000-8000-000000000002','30000000-0000-4000-8000-000000000001',
    '20000000-0000-4000-8000-000000000002','40000000-0000-4000-8000-000000000002',750,'PENDING');

  v_result:=public.confirm_mpesa_partner_ad_payment(
    'PARTNER_AD:10000000-0000-4000-8000-000000000002:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
    'provider-future-paid',750,'MZN');
  if (select status from public.partner_ad_campaigns where id='40000000-0000-4000-8000-000000000002')<>'APPROVED' then
    raise exception 'F400 activated a campaign before its contracted start date';
  end if;
  if (select status from public.partner_ad_payment_orders where id='50000000-0000-4000-8000-000000000002')<>'PAID' then
    raise exception 'Future campaign payment order was not settled';
  end if;
  select count(*) into v_count from public.notifications where resource_id='50000000-0000-4000-8000-000000000002';
  if v_count<>1 then raise exception 'F403 duplicated or omitted canonical payment notification: %',v_count; end if;

  -- A currently deliverable campaign activates immediately on settlement.
  insert into public.financial_documents(id,status)
  values ('10000000-0000-4000-8000-000000000003','PENDING');
  insert into public.financial_payments(id,reference,method,partner_account_id,status,amount_mzn,currency,document_id)
  values ('20000000-0000-4000-8000-000000000003','PARTNER_AD:10000000-0000-4000-8000-000000000003:cccccccccccccccccccccccccccccccc',
    'MPESA','30000000-0000-4000-8000-000000000001','PENDING',900,'MZN','10000000-0000-4000-8000-000000000003');
  insert into public.partner_ad_campaigns(id,account_id,title,starts_at,ends_at,status)
  values ('40000000-0000-4000-8000-000000000003','30000000-0000-4000-8000-000000000001',
    'Current campaign',now()-interval '1 hour',now()+interval '9 days','APPROVED');
  insert into public.partner_ad_payment_orders(id,account_id,financial_payment_id,campaign_id,amount_mzn,status)
  values ('50000000-0000-4000-8000-000000000003','30000000-0000-4000-8000-000000000001',
    '20000000-0000-4000-8000-000000000003','40000000-0000-4000-8000-000000000003',900,'PENDING');

  perform public.confirm_mpesa_partner_ad_payment(
    'PARTNER_AD:10000000-0000-4000-8000-000000000003:cccccccccccccccccccccccccccccccc',
    'provider-current-paid',900,'MZN');
  if (select status from public.partner_ad_campaigns where id='40000000-0000-4000-8000-000000000003')<>'ACTIVE' then
    raise exception 'F400 did not activate a campaign inside its contracted window';
  end if;

  -- Failure status transition produces exactly one canonical notification.
  insert into public.financial_documents(id,status)
  values ('10000000-0000-4000-8000-000000000004','PENDING');
  insert into public.financial_payments(id,reference,method,partner_account_id,status,amount_mzn,currency,document_id)
  values ('20000000-0000-4000-8000-000000000004','PARTNER_AD:10000000-0000-4000-8000-000000000004:dddddddddddddddddddddddddddddddd',
    'MPESA','30000000-0000-4000-8000-000000000001','PENDING',600,'MZN','10000000-0000-4000-8000-000000000004');
  insert into public.partner_ad_campaigns(id,account_id,title,starts_at,ends_at,status)
  values ('40000000-0000-4000-8000-000000000004','30000000-0000-4000-8000-000000000001',
    'Failed campaign',now(),now()+interval '9 days','APPROVED');
  insert into public.partner_ad_payment_orders(id,account_id,financial_payment_id,campaign_id,amount_mzn,status)
  values ('50000000-0000-4000-8000-000000000004','30000000-0000-4000-8000-000000000001',
    '20000000-0000-4000-8000-000000000004','40000000-0000-4000-8000-000000000004',600,'PENDING');

  perform public.fail_mpesa_partner_ad_payment(
    'PARTNER_AD:10000000-0000-4000-8000-000000000004:dddddddddddddddddddddddddddddddd',
    'provider-failure',600,'MZN');
  select count(*) into v_count from public.notifications where resource_id='50000000-0000-4000-8000-000000000004';
  if v_count<>1 then raise exception 'F404 duplicated or omitted canonical failure notification: %',v_count; end if;
end
$verify$;
