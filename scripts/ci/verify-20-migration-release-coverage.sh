#!/usr/bin/env bash
set -euo pipefail

workflow=".github/workflows/ci.yml"
test -f "$workflow"

migrations=(
  20261125120000_f356_admin_platform_staff_governance.sql
  20261125120500_f357_admin_platform_staff_governance_directory.sql
  20261224040000_platform_admin_rbac_roles_and_permissions.sql
  20261224050000_admin_platform_staff_role_assignment.sql
  20261224060000_retire_external_partner_portal.sql
  20261224070000_partner_backoffice_permission_policies.sql
  20261224080000_partner_backoffice_rbac_alignment.sql
  20261219100204_b8_t05_requester_quote_decision.sql
  20261219110000_b8_t05_assignment_notifications.sql
  20261219120000_b8_t05_service_request_delivery.sql
  20261219130000_b8_t05_assignee_execution_start.sql
  20261219140000_b8_t05_service_request_safe_retries.sql
  20261219150000_b8_t05_service_quote_validity.sql
  20261221100000_guard_credit_purchase_manual_settlement.sql
  20261221105000_b6_partner_bank_transfer_proof_upload.sql
  20261221120000_b6_require_partner_bank_transfer_proof.sql
  20261221130000_b6_clear_stale_partner_payment_proof.sql
  20261221140000_b6_guard_partner_refund_reference_collision.sql
  20261221150000_b6_reconcile_payment_before_partner_refund.sql
  20261221160000_b6_partner_refund_ledger_idempotency.sql
  20261221170000_b6_credit_refund_source_reconciliation.sql
  20261221180000_b6_credit_ledger_append_only.sql
  20261221190000_b6_wallet_balance_rpc_only.sql
  20261221200000_b6_credit_purchase_payment_method_guard.sql
  20261221210000_b6_mpesa_credit_purchase_end_to_end.sql
  20261221220000_b6_partner_proof_single_upload_guard.sql
  20261221230000_b8_private_partner_access_grants_rls_forward.sql
  20261221232000_b10_partner_opportunity_owner_policy_forward_fix.sql
  20261221235000_partner_access_claim_execute_grants.sql
  20261221240000_b8_t10_listing_status_rpc_boundary.sql
  20261221250000_b8_t12_rls_initplan_optimization.sql
  20261224081000_retire_partner_payment_proof_upload.sql
  20261224082000_partner_entitlement_status_backoffice_rpc.sql
  20261224083000_harden_legacy_platform_role_permissions.sql
  20261224084000_retire_legacy_partner_operating_models.sql
  20261225100000_partner_account_backoffice_read_policy.sql
  20261225110000_financial_and_audit_append_only_service_role_hardening.sql
  20261225130000_index_active_public_foreign_keys.sql
  20261225120000_consolidate_partner_backoffice_rls_policies.sql
  20261225140000_retire_partner_portal_read_policies.sql
  20261224090000_repair_ad_delivery_event_writer_forward.sql
  20261227120000_fix_credit_wallet_adjustment_immutable_event_flow.sql
  20261227140000_validate_partner_contract_renewal_status.sql
  20261228090000_f311_validate_service_order_refund_payment_link.sql
  20261222130000_b8_t05_revoke_legacy_quote_response_rpc.sql
  20261228100000_f326_partner_bank_transfer_account_match.sql
  20261228110000_f405_partner_campaign_refund_idempotent_result.sql
  20261228123000_business_special_tags_foundation.sql
  20261231090000_platform_staff_operations_rbac.sql
  20261231091000_opportunity_applications_and_contact_inbox.sql
  20261231092000_catalogue_repository_reviews_and_business_media.sql
  20261231100000_business_trust_requests_and_dossiers.sql
  20261231110000_certified_recommendations_profile.sql
  20261231200000_advertising_refund_and_inventory_forward.sql
  20261231210000_request_role_from_current_claims.sql
  20261231220000_retire_partner_portal_flag_from_functions.sql
  20261231230000_partner_cycle_functions_and_roles.sql
)

for migration in "${migrations[@]}"; do
  path="supabase/migrations/$migration"
  test -s "$path" || { echo "Missing migration: $path" >&2; exit 1; }
  grep -Fq -- "-f $path" "$workflow" || {
    echo "Migration is not applied by CI: $path" >&2
    exit 1
  }
done

if [[ "${#migrations[@]}" -ne 57 ]]; then
  echo "Expected exactly 57 reviewed migration files" >&2
  exit 1
fi

# Every timestamp must identify exactly one SQL file.
declare -A seen_versions=()
while IFS= read -r file; do
  version="${file:0:14}"
  [[ "$version" =~ ^[0-9]{14}$ ]] || continue
  if [[ -n "${seen_versions[$version]:-}" ]]; then
    echo "Duplicate migration version $version: ${seen_versions[$version]} and $file" >&2
    exit 1
  fi
  seen_versions[$version]="$file"
done < <(find supabase/migrations -maxdepth 1 -type f -name '*.sql' -printf '%f\n' | sort)

echo "PASS: all 57 reviewed migration files exist, have isolated CI coverage, and all migration versions are unique."
