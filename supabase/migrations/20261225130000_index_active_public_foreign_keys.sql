-- Cover active public foreign keys identified by Supabase Performance Advisor.
-- M-Pesa-specific keys are intentionally excluded from this remediation scope.
create index if not exists business_contact_interactions_actor_id_idx on public.business_contact_interactions(actor_id);
create index if not exists business_contact_interactions_business_id_idx on public.business_contact_interactions(business_id);
create index if not exists business_contacts_assigned_to_idx on public.business_contacts(assigned_to);
create index if not exists business_contacts_created_by_idx on public.business_contacts(created_by);
create index if not exists business_promotion_payment_confirmations_confirmed_by_idx on public.business_promotion_payment_confirmations(confirmed_by);
create index if not exists notification_delivery_failures_acknowledged_by_idx on public.notification_delivery_failures(acknowledged_by);
create index if not exists partner_ad_payment_orders_proof_submitted_by_idx on public.partner_ad_payment_orders(proof_submitted_by);
create index if not exists partner_contracts_renewal_owner_user_id_idx on public.partner_contracts(renewal_owner_user_id);
create index if not exists partner_relationship_action_history_account_id_idx on public.partner_relationship_action_history(account_id);
create index if not exists platform_staff_audit_log_actor_user_id_fk_idx on public.platform_staff_audit_log(actor_user_id);
create index if not exists professional_contact_notes_contact_user_id_idx on public.professional_contact_notes(contact_user_id);
create index if not exists service_request_admin_events_actor_user_id_idx on public.service_request_admin_events(actor_user_id);
create index if not exists service_request_admin_events_new_assigned_to_idx on public.service_request_admin_events(new_assigned_to);
create index if not exists service_request_admin_events_old_assigned_to_idx on public.service_request_admin_events(old_assigned_to);
create index if not exists service_request_deliveries_completed_by_idx on public.service_request_deliveries(completed_by);
create index if not exists service_request_status_events_actor_user_id_idx on public.service_request_status_events(actor_user_id);
