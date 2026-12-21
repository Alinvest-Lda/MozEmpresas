-- Wallet balances must change only through audited transactional RPCs.
-- SECURITY DEFINER business procedures retain their owner's table privileges.
revoke insert, update, delete, truncate on table public.business_credit_wallets from service_role;
