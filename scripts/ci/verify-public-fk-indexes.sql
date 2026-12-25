do $verify_fk_indexes$
declare v_expected text[] := array[
'business_contact_interactions_actor_id_idx','business_contact_interactions_business_id_idx',
'business_contacts_assigned_to_idx','business_contacts_created_by_idx',
'business_promotion_payment_confirmations_confirmed_by_idx',
'notification_delivery_failures_acknowledged_by_idx',
'partner_ad_payment_orders_proof_submitted_by_idx','partner_contracts_renewal_owner_user_id_idx',
'partner_relationship_action_history_account_id_idx','platform_staff_audit_log_actor_user_id_fk_idx',
'professional_contact_notes_contact_user_id_idx','service_request_admin_events_actor_user_id_idx',
'service_request_admin_events_new_assigned_to_idx','service_request_admin_events_old_assigned_to_idx',
'service_request_deliveries_completed_by_idx','service_request_status_events_actor_user_id_idx'
]; v_missing text[];
begin
 select array_agg(x) into v_missing from unnest(v_expected) x where to_regclass('public.'||x) is null;
 if v_missing is not null then raise exception 'Missing FK coverage indexes: %',v_missing; end if;
end
$verify_fk_indexes$;
