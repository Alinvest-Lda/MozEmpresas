-- Enforce one credit refund ledger movement per partner advertising campaign.
-- Existing duplicates abort the migration rather than being silently reconciled.
do $migration$
begin
  if exists (
    select 1
    from public.credit_transactions
    where reference_type='PARTNER_AD_CAMPAIGN'
      and type='REFUND'
      and reference_id is not null
    group by reference_id
    having count(*)>1
  ) then
    raise exception 'B6.7_DUPLICATE_PARTNER_CAMPAIGN_REFUND_LEDGER_ROWS';
  end if;

  create unique index if not exists credit_transactions_partner_campaign_refund_once_uidx
    on public.credit_transactions(reference_type,reference_id)
    where reference_type='PARTNER_AD_CAMPAIGN'
      and type='REFUND'
      and reference_id is not null;
end
$migration$;
