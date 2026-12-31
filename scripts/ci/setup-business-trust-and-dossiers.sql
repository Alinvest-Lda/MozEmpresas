-- Extends the staff-operations fixture with the service order, wallet and payment tables.
-- Shapes were exported from the live baseline plus merged migrations; every routine under
-- test comes from the real migration files applied by the CI job.
CREATE TABLE public.business_credit_wallets (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    business_id uuid NOT NULL,
    balance_credits integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT business_credit_wallets_balance_credits_check CHECK ((balance_credits >= 0))
);
ALTER TABLE ONLY public.business_credit_wallets FORCE ROW LEVEL SECURITY;
CREATE TABLE public.credit_transactions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    wallet_id uuid NOT NULL,
    package_id uuid,
    type text NOT NULL,
    credits integer NOT NULL,
    amount_mzn numeric(12,2),
    reference_type text,
    reference_id uuid,
    description text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT credit_transactions_credits_check CHECK ((credits <> 0)),
    CONSTRAINT credit_transactions_type_check CHECK ((type = ANY (ARRAY['PURCHASE'::text, 'BONUS'::text, 'CONSUMPTION'::text, 'REFUND'::text, 'ADJUSTMENT'::text])))
);
ALTER TABLE ONLY public.credit_transactions FORCE ROW LEVEL SECURITY;
CREATE TABLE public.financial_documents (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    business_id uuid,
    user_id uuid NOT NULL,
    document_type text NOT NULL,
    document_number text NOT NULL,
    status text DEFAULT 'ISSUED'::text NOT NULL,
    amount_mzn numeric(14,2) DEFAULT 0 NOT NULL,
    currency text DEFAULT 'MZN'::text NOT NULL,
    reference_type text,
    reference_id uuid,
    issued_at timestamp with time zone DEFAULT now() NOT NULL,
    due_at timestamp with time zone,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    partner_account_id uuid,
    contract_id uuid,
    engagement_id uuid,
    issued_by_internal_user_id uuid,
    campaign_id uuid,
    CONSTRAINT financial_documents_document_type_check CHECK ((document_type = ANY (ARRAY['INVOICE'::text, 'RECEIPT'::text, 'CREDIT_PURCHASE'::text, 'SERVICE_ORDER'::text, 'AD_PURCHASE'::text]))),
    CONSTRAINT financial_documents_single_owner_check CHECK (((((business_id IS NOT NULL))::integer + ((partner_account_id IS NOT NULL))::integer) = 1)),
    CONSTRAINT financial_documents_status_check CHECK ((status = ANY (ARRAY['DRAFT'::text, 'ISSUED'::text, 'PAID'::text, 'VOID'::text])))
);
ALTER TABLE ONLY public.financial_documents FORCE ROW LEVEL SECURITY;
CREATE TABLE public.financial_payments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    business_id uuid,
    user_id uuid NOT NULL,
    amount_mzn numeric(14,2) NOT NULL,
    currency text DEFAULT 'MZN'::text NOT NULL,
    method text NOT NULL,
    status text DEFAULT 'PENDING'::text NOT NULL,
    reference text,
    proof_url text,
    document_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    confirmed_at timestamp with time zone,
    provider_transaction_id text,
    partner_account_id uuid,
    contract_id uuid,
    engagement_id uuid,
    bank_name text,
    payer_name text,
    transfer_date date,
    verified_by uuid,
    verified_at timestamp with time zone,
    verification_notes text,
    campaign_id uuid,
    mpesa_customer_msisdn text,
    mpesa_third_party_reference text,
    mpesa_conversation_id text,
    mpesa_response_code text,
    mpesa_response_desc text,
    mpesa_requested_at timestamp with time zone,
    mpesa_transaction_status text,
    mpesa_status_response_code text,
    mpesa_status_response_desc text,
    mpesa_status_checked_at timestamp with time zone,
    mpesa_status_check_count integer DEFAULT 0 NOT NULL,
    expires_at timestamp with time zone,
    CONSTRAINT financial_payments_amount_mzn_check CHECK ((amount_mzn > (0)::numeric)),
    CONSTRAINT financial_payments_method_check CHECK ((method = ANY (ARRAY['MPESA'::text, 'BANK_TRANSFER'::text, 'CREDITS'::text]))),
    CONSTRAINT financial_payments_mpesa_transaction_status_check CHECK (((mpesa_transaction_status IS NULL) OR (mpesa_transaction_status = ANY (ARRAY['Completed'::text, 'Cancelled'::text, 'Expired'::text, 'N/A'::text])))),
    CONSTRAINT financial_payments_single_owner_check CHECK (((((business_id IS NOT NULL))::integer + ((partner_account_id IS NOT NULL))::integer) = 1)),
    CONSTRAINT financial_payments_status_check CHECK ((status = ANY (ARRAY['PENDING'::text, 'CONFIRMED'::text, 'FAILED'::text, 'REFUNDED'::text])))
);
ALTER TABLE ONLY public.financial_payments FORCE ROW LEVEL SECURITY;
CREATE TABLE public.platform_service_adjustments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    order_id uuid NOT NULL,
    business_id uuid NOT NULL,
    adjustment_type text NOT NULL,
    amount_mzn numeric NOT NULL,
    credits integer DEFAULT 0 NOT NULL,
    currency text DEFAULT 'MZN'::text NOT NULL,
    original_payment_id uuid,
    external_refund_reference text,
    reason text NOT NULL,
    actor_user_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT platform_service_adjustments_adjustment_type_check CHECK ((adjustment_type = ANY (ARRAY['CREDIT_REFUND'::text, 'MPESA_REFUND'::text, 'PAYMENT_CANCELLATION'::text]))),
    CONSTRAINT platform_service_adjustments_amount_mzn_check CHECK ((amount_mzn >= (0)::numeric))
);
CREATE TABLE public.platform_service_orders (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    service_id uuid NOT NULL,
    business_id uuid NOT NULL,
    requester_user_id uuid NOT NULL,
    amount_mzn numeric(12,2) NOT NULL,
    currency text DEFAULT 'MZN'::text NOT NULL,
    payment_method text NOT NULL,
    credits_charged integer,
    status text DEFAULT 'PENDING_PAYMENT'::text NOT NULL,
    mpesa_reference text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    starts_at timestamp with time zone,
    ends_at timestamp with time zone,
    renewal_period text,
    auto_renew boolean DEFAULT false NOT NULL,
    renewal_status text DEFAULT 'NONE'::text NOT NULL,
    renewed_from_order_id uuid,
    idempotency_key uuid,
    mpesa_idempotency_key uuid,
    CONSTRAINT platform_service_orders_amount_mzn_check CHECK ((amount_mzn >= (0)::numeric)),
    CONSTRAINT platform_service_orders_dates_check CHECK (((ends_at IS NULL) OR (starts_at IS NULL) OR (ends_at > starts_at))),
    CONSTRAINT platform_service_orders_payment_method_check CHECK ((payment_method = ANY (ARRAY['CREDITS'::text, 'MPESA'::text]))),
    CONSTRAINT platform_service_orders_renewal_period_check CHECK (((renewal_period IS NULL) OR (renewal_period = ANY (ARRAY['MONTHLY'::text, 'ANNUAL'::text])))),
    CONSTRAINT platform_service_orders_renewal_status_check CHECK ((renewal_status = ANY (ARRAY['NONE'::text, 'ACTIVE'::text, 'EXPIRING'::text, 'EXPIRED'::text, 'CANCELLED'::text, 'PENDING_RENEWAL'::text]))),
    CONSTRAINT platform_service_orders_status_check CHECK ((status = ANY (ARRAY['PENDING_PAYMENT'::text, 'PAID'::text, 'PROCESSING'::text, 'COMPLETED'::text, 'CANCELLED'::text, 'FAILED'::text])))
);
ALTER TABLE ONLY public.platform_service_orders FORCE ROW LEVEL SECURITY;
CREATE TABLE public.platform_service_subscriptions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    service_id uuid NOT NULL,
    business_id uuid NOT NULL,
    current_order_id uuid,
    status text DEFAULT 'ACTIVE'::text NOT NULL,
    starts_at timestamp with time zone NOT NULL,
    ends_at timestamp with time zone NOT NULL,
    renewal_period text NOT NULL,
    auto_renew boolean DEFAULT false NOT NULL,
    next_renewal_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT platform_service_subscriptions_check CHECK ((ends_at > starts_at)),
    CONSTRAINT platform_service_subscriptions_renewal_period_check CHECK ((renewal_period = ANY (ARRAY['MONTHLY'::text, 'ANNUAL'::text]))),
    CONSTRAINT platform_service_subscriptions_status_check CHECK ((status = ANY (ARRAY['ACTIVE'::text, 'PAST_DUE'::text, 'EXPIRED'::text, 'CANCELLED'::text])))
);
ALTER TABLE ONLY public.platform_service_subscriptions FORCE ROW LEVEL SECURITY;
CREATE TABLE public.service_requests (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    service_id uuid NOT NULL,
    requester_user_id uuid NOT NULL,
    requester_business_id uuid,
    status text DEFAULT 'REQUESTED'::text NOT NULL,
    requested_price numeric(14,2),
    currency text DEFAULT 'MZN'::text NOT NULL,
    notes text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    assigned_to uuid,
    assigned_at timestamp with time zone,
    quote_expires_at timestamp with time zone,
    CONSTRAINT service_requests_status_check CHECK ((status = ANY (ARRAY['REQUESTED'::text, 'UNDER_REVIEW'::text, 'QUOTED'::text, 'ACCEPTED'::text, 'IN_PROGRESS'::text, 'COMPLETED'::text, 'CANCELLED'::text])))
);
ALTER TABLE ONLY public.service_requests FORCE ROW LEVEL SECURITY;
ALTER TABLE ONLY public.business_credit_wallets
    ADD CONSTRAINT business_credit_wallets_business_id_key UNIQUE (business_id);
ALTER TABLE ONLY public.business_credit_wallets
    ADD CONSTRAINT business_credit_wallets_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.credit_transactions
    ADD CONSTRAINT credit_transactions_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.financial_documents
    ADD CONSTRAINT financial_documents_document_number_key UNIQUE (document_number);
ALTER TABLE ONLY public.financial_documents
    ADD CONSTRAINT financial_documents_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.financial_payments
    ADD CONSTRAINT financial_payments_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.platform_service_adjustments
    ADD CONSTRAINT platform_service_adjustments_external_ref_unique UNIQUE (external_refund_reference);
ALTER TABLE ONLY public.platform_service_adjustments
    ADD CONSTRAINT platform_service_adjustments_one_per_order UNIQUE (order_id);
ALTER TABLE ONLY public.platform_service_adjustments
    ADD CONSTRAINT platform_service_adjustments_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.platform_service_orders
    ADD CONSTRAINT platform_service_orders_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.platform_service_subscriptions
    ADD CONSTRAINT platform_service_subscriptions_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.service_requests
    ADD CONSTRAINT service_requests_pkey PRIMARY KEY (id);
CREATE UNIQUE INDEX credit_transactions_business_promotion_refund_once_uidx ON public.credit_transactions USING btree (reference_type, reference_id) WHERE ((type = 'REFUND'::text) AND (reference_type = 'BUSINESS_PROMOTION_CANCEL'::text) AND (reference_id IS NOT NULL));
CREATE UNIQUE INDEX credit_transactions_credit_purchase_once_uidx ON public.credit_transactions USING btree (reference_type, reference_id) WHERE ((reference_type = 'CREDIT_PURCHASE_REQUEST'::text) AND (type = 'PURCHASE'::text));
CREATE UNIQUE INDEX credit_transactions_partner_campaign_refund_once_uidx ON public.credit_transactions USING btree (reference_type, reference_id) WHERE ((reference_type = 'PARTNER_AD_CAMPAIGN'::text) AND (type = 'REFUND'::text) AND (reference_id IS NOT NULL));
CREATE UNIQUE INDEX credit_transactions_platform_service_refund_once_uidx ON public.credit_transactions USING btree (reference_type, reference_id) WHERE ((type = 'REFUND'::text) AND (reference_type = 'PLATFORM_SERVICE_ORDER'::text) AND (reference_id IS NOT NULL));
CREATE UNIQUE INDEX financial_payments_mpesa_conversation_id_uidx ON public.financial_payments USING btree (mpesa_conversation_id) WHERE (mpesa_conversation_id IS NOT NULL);
CREATE UNIQUE INDEX financial_payments_mpesa_third_party_reference_uidx ON public.financial_payments USING btree (mpesa_third_party_reference) WHERE (mpesa_third_party_reference IS NOT NULL);
CREATE UNIQUE INDEX financial_payments_partner_bank_reference_uidx ON public.financial_payments USING btree (partner_account_id, reference) WHERE ((method = 'BANK_TRANSFER'::text) AND (reference IS NOT NULL) AND (partner_account_id IS NOT NULL));
CREATE UNIQUE INDEX financial_payments_provider_transaction_uidx ON public.financial_payments USING btree (method, provider_transaction_id) WHERE (provider_transaction_id IS NOT NULL);
CREATE UNIQUE INDEX financial_payments_provider_transaction_unique ON public.financial_payments USING btree (provider_transaction_id) WHERE (provider_transaction_id IS NOT NULL);
CREATE UNIQUE INDEX financial_payments_reference_method_pending_uidx ON public.financial_payments USING btree (method, reference) WHERE (reference IS NOT NULL);
CREATE UNIQUE INDEX financial_payments_reference_unique ON public.financial_payments USING btree (reference) WHERE (reference IS NOT NULL);
CREATE UNIQUE INDEX platform_service_orders_business_idempotency_uidx ON public.platform_service_orders USING btree (business_id, idempotency_key) WHERE (idempotency_key IS NOT NULL);
CREATE UNIQUE INDEX platform_service_orders_business_mpesa_idem_uidx ON public.platform_service_orders USING btree (business_id, mpesa_idempotency_key) WHERE (mpesa_idempotency_key IS NOT NULL);
ALTER TABLE ONLY public.business_credit_wallets
    ADD CONSTRAINT business_credit_wallets_business_id_fkey FOREIGN KEY (business_id) REFERENCES public.businesses(id) ON DELETE CASCADE;
ALTER TABLE ONLY public.credit_transactions
    ADD CONSTRAINT credit_transactions_package_id_fkey FOREIGN KEY (package_id) REFERENCES public.credit_packages(id);
ALTER TABLE ONLY public.credit_transactions
    ADD CONSTRAINT credit_transactions_wallet_id_fkey FOREIGN KEY (wallet_id) REFERENCES public.business_credit_wallets(id) ON DELETE RESTRICT;
ALTER TABLE ONLY public.financial_documents
    ADD CONSTRAINT financial_documents_business_id_fkey FOREIGN KEY (business_id) REFERENCES public.businesses(id);
ALTER TABLE ONLY public.financial_documents
    ADD CONSTRAINT financial_documents_issued_by_internal_user_id_fkey FOREIGN KEY (issued_by_internal_user_id) REFERENCES auth.users(id);
ALTER TABLE ONLY public.financial_documents
    ADD CONSTRAINT financial_documents_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);
ALTER TABLE ONLY public.financial_payments
    ADD CONSTRAINT financial_payments_business_id_fkey FOREIGN KEY (business_id) REFERENCES public.businesses(id);
ALTER TABLE ONLY public.financial_payments
    ADD CONSTRAINT financial_payments_document_id_fkey FOREIGN KEY (document_id) REFERENCES public.financial_documents(id);
ALTER TABLE ONLY public.financial_payments
    ADD CONSTRAINT financial_payments_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);
ALTER TABLE ONLY public.financial_payments
    ADD CONSTRAINT financial_payments_verified_by_fkey FOREIGN KEY (verified_by) REFERENCES auth.users(id);
ALTER TABLE ONLY public.platform_service_adjustments
    ADD CONSTRAINT platform_service_adjustments_actor_user_id_fkey FOREIGN KEY (actor_user_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
ALTER TABLE ONLY public.platform_service_adjustments
    ADD CONSTRAINT platform_service_adjustments_business_id_fkey FOREIGN KEY (business_id) REFERENCES public.businesses(id) ON DELETE RESTRICT;
ALTER TABLE ONLY public.platform_service_adjustments
    ADD CONSTRAINT platform_service_adjustments_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.platform_service_orders(id) ON DELETE RESTRICT;
ALTER TABLE ONLY public.platform_service_adjustments
    ADD CONSTRAINT platform_service_adjustments_original_payment_id_fkey FOREIGN KEY (original_payment_id) REFERENCES public.financial_payments(id) ON DELETE RESTRICT;
ALTER TABLE ONLY public.platform_service_orders
    ADD CONSTRAINT platform_service_orders_business_id_fkey FOREIGN KEY (business_id) REFERENCES public.businesses(id) ON DELETE RESTRICT;
ALTER TABLE ONLY public.platform_service_orders
    ADD CONSTRAINT platform_service_orders_renewed_from_order_id_fkey FOREIGN KEY (renewed_from_order_id) REFERENCES public.platform_service_orders(id);
ALTER TABLE ONLY public.platform_service_orders
    ADD CONSTRAINT platform_service_orders_requester_user_id_fkey FOREIGN KEY (requester_user_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
ALTER TABLE ONLY public.platform_service_orders
    ADD CONSTRAINT platform_service_orders_service_id_fkey FOREIGN KEY (service_id) REFERENCES public.platform_services(id) ON DELETE RESTRICT;
ALTER TABLE ONLY public.platform_service_subscriptions
    ADD CONSTRAINT platform_service_subscriptions_business_id_fkey FOREIGN KEY (business_id) REFERENCES public.businesses(id) ON DELETE CASCADE;
ALTER TABLE ONLY public.platform_service_subscriptions
    ADD CONSTRAINT platform_service_subscriptions_current_order_id_fkey FOREIGN KEY (current_order_id) REFERENCES public.platform_service_orders(id) ON DELETE SET NULL;
ALTER TABLE ONLY public.platform_service_subscriptions
    ADD CONSTRAINT platform_service_subscriptions_service_id_fkey FOREIGN KEY (service_id) REFERENCES public.platform_services(id) ON DELETE RESTRICT;
ALTER TABLE ONLY public.service_requests
    ADD CONSTRAINT service_requests_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES auth.users(id) ON DELETE SET NULL;
ALTER TABLE ONLY public.service_requests
    ADD CONSTRAINT service_requests_requester_business_id_fkey FOREIGN KEY (requester_business_id) REFERENCES public.businesses(id) ON DELETE SET NULL;
ALTER TABLE ONLY public.service_requests
    ADD CONSTRAINT service_requests_requester_user_id_fkey FOREIGN KEY (requester_user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE ONLY public.service_requests
    ADD CONSTRAINT service_requests_service_id_fkey FOREIGN KEY (service_id) REFERENCES public.platform_services(id) ON DELETE RESTRICT;
ALTER TABLE public.business_credit_wallets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.credit_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.financial_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.financial_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_service_adjustments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_service_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_service_subscriptions ENABLE ROW LEVEL SECURITY;
CREATE POLICY "service requests platform staff read" ON public.service_requests FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.platform_members pm
  WHERE ((pm.user_id = ( SELECT auth.uid() AS uid)) AND (pm.active = true) AND (pm.role = 'super_admin'::text)))));
CREATE POLICY "service requests platform staff update" ON public.service_requests FOR UPDATE TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.platform_members pm
  WHERE ((pm.user_id = ( SELECT auth.uid() AS uid)) AND (pm.active = true) AND (pm.role = 'super_admin'::text))))) WITH CHECK (((status = ANY (ARRAY['REQUESTED'::text, 'UNDER_REVIEW'::text, 'QUOTED'::text, 'ACCEPTED'::text, 'IN_PROGRESS'::text, 'COMPLETED'::text])) AND (EXISTS ( SELECT 1
   FROM public.platform_members pm
  WHERE ((pm.user_id = ( SELECT auth.uid() AS uid)) AND (pm.active = true) AND (pm.role = 'super_admin'::text))))));
CREATE POLICY "service requests requester create" ON public.service_requests FOR INSERT TO authenticated WITH CHECK (((requester_user_id = ( SELECT auth.uid() AS uid)) AND ((requester_business_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.businesses b
  WHERE ((b.id = service_requests.requester_business_id) AND (b.archived_at IS NULL) AND (b.owner_id = ( SELECT auth.uid() AS uid))))) OR (EXISTS ( SELECT 1
   FROM (public.business_members bm
     JOIN public.businesses b ON ((b.id = bm.business_id)))
  WHERE ((bm.business_id = service_requests.requester_business_id) AND (bm.user_id = ( SELECT auth.uid() AS uid)) AND (bm.role = ANY (ARRAY['owner'::text, 'admin'::text, 'operator'::text])) AND (b.archived_at IS NULL)))))));
CREATE POLICY "service requests requester read" ON public.service_requests FOR SELECT TO authenticated USING (((requester_user_id = ( SELECT auth.uid() AS uid)) OR (EXISTS ( SELECT 1
   FROM public.businesses b
  WHERE ((b.id = service_requests.requester_business_id) AND (b.owner_id = ( SELECT auth.uid() AS uid))))) OR (EXISTS ( SELECT 1
   FROM public.business_members bm
  WHERE ((bm.business_id = service_requests.requester_business_id) AND (bm.user_id = ( SELECT auth.uid() AS uid)))))));
ALTER TABLE public.service_requests ENABLE ROW LEVEL SECURITY;;
create or replace function auth.jwt() returns jsonb language sql stable
as $$ select jsonb_build_object('email',coalesce(current_setting('request.jwt.claim.email',true),'')) $$;
create table if not exists public.partner_ad_payment_adjustments(external_refund_reference text);
create table if not exists public.partner_ad_payment_orders(external_refund_reference text);
grant select on public.service_requests,public.platform_service_orders to authenticated;
grant insert on public.service_requests to authenticated;
grant select on public.platform_services,public.businesses,public.business_members to authenticated;
grant select on storage.objects to anon;
