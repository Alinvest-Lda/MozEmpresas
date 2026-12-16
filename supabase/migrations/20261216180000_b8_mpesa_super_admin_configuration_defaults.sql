-- B8: apply the confirmed ALINVEST shortcode and sandbox test defaults.
-- The credential-management RPC and read-only Super Admin RPC already exist
-- from the earlier vault-configuration migration. Keep this migration limited
-- to defaults; do not recreate or text-rewrite security-sensitive RPC bodies.
alter table private.mpesa_gateway_config
  alter column service_provider_code set default '902809',
  alter column sandbox_test_amount set default 500;
