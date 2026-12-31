-- Disposable PostgreSQL fixture for the staff operations and user journey migrations.
-- Table shapes were exported from the live baseline plus the merged migrations; the routines
-- under test come from the real migration files applied by the CI job.
do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='postgres') then create role postgres superuser; end if;
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end;
$roles$;
create schema auth;
create schema storage;
create table auth.users(id uuid primary key,email text);
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create table storage.buckets(id text primary key,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);
create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text,name text,metadata jsonb);
alter table storage.objects enable row level security;
create function storage.foldername(name text) returns text[] language sql immutable as $$select (string_to_array(name,'/'))[1:array_length(string_to_array(name,'/'),1)-1]$$;
grant usage on schema public,auth,storage to anon,authenticated,service_role;
grant select,insert,update,delete on storage.objects to authenticated;
create type public.opportunity_status as enum('DRAFT','PUBLISHED','CLOSED','ARCHIVED');
create type public.opportunity_type as enum('CONTEST','CALL','TENDER','FUNDING','PARTNERSHIP','TRAINING','EVENT','BUSINESS','OTHER','PROGRAM','AWARD_SCHOLARSHIP','EXPRESSION_OF_INTEREST','YOUTH_INITIATIVE','ENTREPRENEUR_SUPPORT','INNOVATION_TECH','EXPORT_INTERNATIONAL');
create type public.listing_status as enum('DRAFT','PUBLISHED','PAUSED','SOLD_OUT','ARCHIVED');
create type public.listing_type as enum('PRODUCT','SERVICE');

CREATE TABLE public.ad_products (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    code text NOT NULL,
    name text NOT NULL,
    placement text NOT NULL,
    description text,
    duration_days integer NOT NULL,
    direct_price_mzn numeric(12,2) NOT NULL,
    credit_price integer NOT NULL,
    capacity integer DEFAULT 1 NOT NULL,
    active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    access_type text DEFAULT 'PAID'::text NOT NULL,
    audience_level text DEFAULT 'GENERAL'::text NOT NULL,
    slot text,
    CONSTRAINT ad_products_access_type_check CHECK ((access_type = ANY (ARRAY['FREE'::text, 'PAID'::text]))),
    CONSTRAINT ad_products_audience_level_check CHECK ((audience_level = ANY (ARRAY['GENERAL'::text, 'TARGETED'::text]))),
    CONSTRAINT ad_products_capacity_check CHECK ((capacity > 0)),
    CONSTRAINT ad_products_credit_price_check CHECK ((credit_price > 0)),
    CONSTRAINT ad_products_direct_price_mzn_check CHECK ((direct_price_mzn >= (0)::numeric)),
    CONSTRAINT ad_products_duration_days_check CHECK ((duration_days > 0)),
    CONSTRAINT ad_products_placement_check CHECK ((placement = ANY (ARRAY['DIRECTORY'::text, 'MARKETPLACE'::text, 'HOME'::text, 'OPPORTUNITIES'::text])))
);
ALTER TABLE ONLY public.ad_products FORCE ROW LEVEL SECURITY;
CREATE TABLE public.business_admin_audit_log (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    business_id uuid NOT NULL,
    actor_user_id uuid,
    action text NOT NULL,
    old_owner_id uuid,
    new_owner_id uuid,
    old_is_public boolean,
    new_is_public boolean,
    old_archived_at timestamp with time zone,
    new_archived_at timestamp with time zone,
    reason text NOT NULL,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT business_admin_audit_log_action_check CHECK ((action = ANY (ARRAY['OWNERSHIP_TRANSFERRED'::text, 'VISIBILITY_CHANGED'::text, 'BUSINESS_ARCHIVED'::text, 'BUSINESS_RESTORED'::text]))),
    CONSTRAINT business_admin_audit_log_reason_check CHECK (((length(TRIM(BOTH FROM reason)) >= 8) AND (length(TRIM(BOTH FROM reason)) <= 500)))
);
CREATE TABLE public.business_categories (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    slug text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);
ALTER TABLE ONLY public.business_categories FORCE ROW LEVEL SECURITY;
CREATE TABLE public.business_members (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    business_id uuid NOT NULL,
    user_id uuid NOT NULL,
    role text DEFAULT 'member'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT business_members_role_check CHECK ((role = ANY (ARRAY['owner'::text, 'admin'::text, 'operator'::text, 'member'::text, 'viewer'::text])))
);
ALTER TABLE ONLY public.business_members FORCE ROW LEVEL SECURITY;
CREATE TABLE public.businesses (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    owner_id uuid NOT NULL,
    name text NOT NULL,
    slug text NOT NULL,
    description text,
    category_id uuid,
    location text,
    phone text,
    email text,
    website text,
    logo_url text,
    is_public boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    cover_url text,
    archived_at timestamp with time zone
);
ALTER TABLE ONLY public.businesses FORCE ROW LEVEL SECURITY;
COMMENT ON COLUMN public.businesses.archived_at IS 'Soft-delete timestamp. Archived businesses remain available for historical/commercial integrity but are excluded from public discovery.';
CREATE TABLE public.commerce_order_events (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    order_id uuid NOT NULL,
    actor_user_id uuid,
    from_status text,
    to_status text NOT NULL,
    note text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    event_type text DEFAULT 'STATUS_CHANGED'::text NOT NULL,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT commerce_order_events_event_type_check CHECK ((event_type = ANY (ARRAY['STATUS_CHANGED'::text, 'PAYMENT_UPDATED'::text, 'FULFILLMENT_UPDATED'::text, 'ORDER_CREATED'::text, 'CANCELLED'::text])))
);
ALTER TABLE ONLY public.commerce_order_events FORCE ROW LEVEL SECURITY;
CREATE TABLE public.commerce_order_items (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    order_id uuid NOT NULL,
    listing_id uuid,
    seller_business_id uuid,
    title text NOT NULL,
    type text NOT NULL,
    quantity numeric(12,2) DEFAULT 1 NOT NULL,
    unit_price numeric(14,2) DEFAULT 0 NOT NULL,
    currency text DEFAULT 'MZN'::text NOT NULL,
    line_total numeric(14,2) DEFAULT 0 NOT NULL,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT commerce_order_items_type_check CHECK ((type = ANY (ARRAY['PRODUCT'::text, 'SERVICE'::text, 'PLATFORM_SERVICE'::text])))
);
ALTER TABLE ONLY public.commerce_order_items FORCE ROW LEVEL SECURITY;
CREATE TABLE public.commerce_orders (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    buyer_user_id uuid NOT NULL,
    buyer_business_id uuid,
    status text DEFAULT 'PENDING'::text NOT NULL,
    currency text DEFAULT 'MZN'::text NOT NULL,
    subtotal numeric(14,2) DEFAULT 0 NOT NULL,
    total numeric(14,2) DEFAULT 0 NOT NULL,
    notes text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    payment_status text DEFAULT 'NOT_REQUIRED'::text NOT NULL,
    payment_reference text,
    paid_at timestamp with time zone,
    fulfillment_status text DEFAULT 'NOT_STARTED'::text NOT NULL,
    service_started_at timestamp with time zone,
    completed_at timestamp with time zone,
    CONSTRAINT commerce_orders_fulfillment_status_check CHECK ((fulfillment_status = ANY (ARRAY['NOT_STARTED'::text, 'IN_PROGRESS'::text, 'DELIVERED'::text, 'COMPLETED'::text, 'CANCELLED'::text]))),
    CONSTRAINT commerce_orders_payment_status_check CHECK ((payment_status = ANY (ARRAY['NOT_REQUIRED'::text, 'PENDING'::text, 'PROOF_SUBMITTED'::text, 'PAID'::text, 'FAILED'::text, 'REFUNDED'::text]))),
    CONSTRAINT commerce_orders_status_check CHECK ((status = ANY (ARRAY['INTERESTED'::text, 'CONTACTED'::text, 'NEGOTIATING'::text, 'AGREED'::text, 'COMPLETED'::text, 'CANCELLED'::text])))
);
ALTER TABLE ONLY public.commerce_orders FORCE ROW LEVEL SECURITY;
CREATE TABLE public.contact_messages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    email text NOT NULL,
    phone text,
    subject text NOT NULL,
    message text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT contact_messages_email_check CHECK (((char_length(TRIM(BOTH FROM email)) >= 3) AND (char_length(TRIM(BOTH FROM email)) <= 180))),
    CONSTRAINT contact_messages_message_check CHECK (((char_length(TRIM(BOTH FROM message)) >= 5) AND (char_length(TRIM(BOTH FROM message)) <= 5000))),
    CONSTRAINT contact_messages_name_check CHECK (((char_length(TRIM(BOTH FROM name)) >= 2) AND (char_length(TRIM(BOTH FROM name)) <= 120))),
    CONSTRAINT contact_messages_subject_check CHECK (((char_length(TRIM(BOTH FROM subject)) >= 2) AND (char_length(TRIM(BOTH FROM subject)) <= 120)))
);
ALTER TABLE ONLY public.contact_messages FORCE ROW LEVEL SECURITY;
CREATE TABLE public.credit_packages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    code text NOT NULL,
    name text NOT NULL,
    credit_volume integer NOT NULL,
    price_mzn numeric(12,2) NOT NULL,
    active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT credit_packages_credit_volume_check CHECK ((credit_volume > 0)),
    CONSTRAINT credit_packages_price_mzn_check CHECK ((price_mzn >= (0)::numeric))
);
ALTER TABLE ONLY public.credit_packages FORCE ROW LEVEL SECURITY;
CREATE TABLE public.listing_categories (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    slug text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);
ALTER TABLE ONLY public.listing_categories FORCE ROW LEVEL SECURITY;
CREATE TABLE public.listing_moderation_events (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    listing_id uuid NOT NULL,
    actor_user_id uuid,
    old_status public.listing_status,
    new_status public.listing_status NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    action_reason text
);
CREATE TABLE public.listings (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    owner_id uuid NOT NULL,
    business_id uuid,
    title text NOT NULL,
    slug text NOT NULL,
    description text NOT NULL,
    category_id uuid,
    type public.listing_type NOT NULL,
    price numeric(14,2),
    currency character(3) DEFAULT 'MZN'::bpchar NOT NULL,
    status public.listing_status DEFAULT 'DRAFT'::public.listing_status NOT NULL,
    location text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);
ALTER TABLE ONLY public.listings FORCE ROW LEVEL SECURITY;
CREATE TABLE public.notification_delivery_failures (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    source_module text NOT NULL,
    source_function text NOT NULL,
    resource_type text NOT NULL,
    resource_id uuid NOT NULL,
    sqlstate_code text NOT NULL,
    occurred_at timestamp with time zone DEFAULT now() NOT NULL,
    acknowledged_at timestamp with time zone,
    acknowledged_by uuid,
    acknowledgement_note text,
    CONSTRAINT notification_delivery_failure_ack_pair CHECK ((((acknowledged_at IS NULL) AND (acknowledged_by IS NULL) AND (acknowledgement_note IS NULL)) OR ((acknowledged_at IS NOT NULL) AND (acknowledged_by IS NOT NULL) AND ((length(TRIM(BOTH FROM COALESCE(acknowledgement_note, ''::text))) >= 8) AND (length(TRIM(BOTH FROM COALESCE(acknowledgement_note, ''::text))) <= 500))))),
    CONSTRAINT notification_delivery_failures_resource_type_check CHECK (((length(resource_type) >= 1) AND (length(resource_type) <= 80))),
    CONSTRAINT notification_delivery_failures_source_function_check CHECK (((length(source_function) >= 1) AND (length(source_function) <= 120))),
    CONSTRAINT notification_delivery_failures_source_module_check CHECK (((length(source_module) >= 1) AND (length(source_module) <= 80))),
    CONSTRAINT notification_delivery_failures_sqlstate_code_check CHECK (((length(sqlstate_code) = 5) AND (sqlstate_code !~ '[^0-9A-Z]'::text)))
);
CREATE TABLE public.notifications (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    type text NOT NULL,
    title text NOT NULL,
    body text,
    resource_type text,
    resource_id uuid,
    read_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);
ALTER TABLE ONLY public.notifications FORCE ROW LEVEL SECURITY;
CREATE TABLE public.opportunities (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    owner_id uuid NOT NULL,
    title text NOT NULL,
    slug text NOT NULL,
    type public.opportunity_type NOT NULL,
    status public.opportunity_status DEFAULT 'DRAFT'::public.opportunity_status NOT NULL,
    description text NOT NULL,
    organization text,
    location text,
    opens_at timestamp with time zone,
    closes_at timestamp with time zone,
    requirements text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    partner_account_id uuid
);
ALTER TABLE ONLY public.opportunities FORCE ROW LEVEL SECURITY;
CREATE TABLE public.opportunity_application_events (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    application_id uuid NOT NULL,
    actor_user_id uuid,
    previous_status text,
    new_status text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    event_type text NOT NULL,
    old_status text,
    CONSTRAINT opportunity_application_events_event_type_check CHECK ((event_type = ANY (ARRAY['SUBMITTED'::text, 'STATUS_CHANGED'::text, 'BASELINE'::text])))
);
CREATE TABLE public.opportunity_applications (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    opportunity_id uuid NOT NULL,
    applicant_user_id uuid NOT NULL,
    applicant_business_id uuid,
    cover_note text,
    status text DEFAULT 'SUBMITTED'::text NOT NULL,
    submitted_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT opportunity_applications_status_check CHECK ((status = ANY (ARRAY['DRAFT'::text, 'SUBMITTED'::text, 'UNDER_REVIEW'::text, 'SHORTLISTED'::text, 'ACCEPTED'::text, 'REJECTED'::text, 'WITHDRAWN'::text])))
);
ALTER TABLE ONLY public.opportunity_applications FORCE ROW LEVEL SECURITY;
CREATE TABLE public.opportunity_events (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    opportunity_id uuid NOT NULL,
    actor_user_id uuid,
    event_type text NOT NULL,
    old_status text,
    new_status text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    action_reason text,
    CONSTRAINT opportunity_events_event_type_check CHECK ((event_type = ANY (ARRAY['CREATED'::text, 'STATUS_CHANGED'::text, 'BASELINE'::text])))
);
CREATE TABLE public.partner_ad_products (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    code text NOT NULL,
    name text NOT NULL,
    description text NOT NULL,
    placement text NOT NULL,
    duration_days integer NOT NULL,
    price_mzn numeric,
    capacity integer DEFAULT 1 NOT NULL,
    active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    surface text,
    slot text,
    credit_price integer,
    CONSTRAINT partner_ad_products_credit_price_check CHECK (((credit_price IS NULL) OR (credit_price > 0)))
);
ALTER TABLE ONLY public.partner_ad_products FORCE ROW LEVEL SECURITY;
CREATE TABLE public.platform_members (
    user_id uuid NOT NULL,
    role text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT platform_members_role_check CHECK ((role = ANY (ARRAY['super_admin'::text, 'system_admin'::text, 'operations_manager'::text, 'content_manager'::text, 'commercial_manager'::text, 'partnerships_manager'::text, 'intelligence_analyst'::text, 'auditor'::text, 'admin'::text, 'operator'::text, 'support'::text])))
);
ALTER TABLE ONLY public.platform_members FORCE ROW LEVEL SECURITY;
CREATE TABLE public.platform_plans (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    code text NOT NULL,
    name text NOT NULL,
    description text,
    monthly_price numeric(12,2) DEFAULT 0 NOT NULL,
    currency text DEFAULT 'MZN'::text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);
ALTER TABLE ONLY public.platform_plans FORCE ROW LEVEL SECURITY;
CREATE TABLE public.platform_services (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    slug text NOT NULL,
    name text NOT NULL,
    description text NOT NULL,
    category text NOT NULL,
    price numeric(14,2),
    currency text DEFAULT 'MZN'::text NOT NULL,
    billing text DEFAULT 'ONE_TIME'::text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    default_term_days integer,
    renewal_period text,
    CONSTRAINT platform_services_billing_check CHECK ((billing = ANY (ARRAY['ONE_TIME'::text, 'MONTHLY'::text, 'ANNUAL'::text, 'QUOTE'::text]))),
    CONSTRAINT platform_services_renewal_period_check CHECK (((renewal_period IS NULL) OR (renewal_period = ANY (ARRAY['MONTHLY'::text, 'ANNUAL'::text]))))
);
ALTER TABLE ONLY public.platform_services FORCE ROW LEVEL SECURITY;
CREATE TABLE public.profiles (
    id uuid NOT NULL,
    full_name text DEFAULT ''::text NOT NULL,
    location text,
    website text,
    bio text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    user_type text DEFAULT 'empresa'::text NOT NULL,
    account_status text DEFAULT 'ACTIVE'::text NOT NULL,
    deactivated_at timestamp with time zone,
    deletion_requested_at timestamp with time zone,
    CONSTRAINT profiles_account_status_check CHECK ((account_status = ANY (ARRAY['ACTIVE'::text, 'INACTIVE'::text, 'DELETED'::text]))),
    CONSTRAINT profiles_user_type_check CHECK ((user_type = ANY (ARRAY['empresa'::text, 'profissional'::text, 'parceiro'::text])))
);
ALTER TABLE ONLY public.profiles FORCE ROW LEVEL SECURITY;
CREATE TABLE public.support_messages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    ticket_id uuid NOT NULL,
    sender_user_id uuid,
    sender_role text DEFAULT 'USER'::text NOT NULL,
    body text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT support_messages_sender_role_check CHECK ((sender_role = ANY (ARRAY['USER'::text, 'BACKOFFICE'::text])))
);
ALTER TABLE ONLY public.support_messages FORCE ROW LEVEL SECURITY;
CREATE TABLE public.support_ticket_events (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    ticket_id uuid NOT NULL,
    actor_user_id uuid,
    event_type text NOT NULL,
    previous_value text,
    new_value text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    old_status text,
    new_status text,
    old_priority text,
    new_priority text,
    old_assigned_to uuid,
    new_assigned_to uuid,
    action_reason text,
    CONSTRAINT support_ticket_events_event_type_check CHECK ((event_type = ANY (ARRAY['CREATED'::text, 'STATUS_CHANGED'::text, 'PRIORITY_CHANGED'::text, 'ASSIGNED'::text, 'UNASSIGNED'::text])))
);
CREATE TABLE public.support_tickets (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    business_id uuid,
    area text NOT NULL,
    subject text NOT NULL,
    status text DEFAULT 'OPEN'::text NOT NULL,
    priority text DEFAULT 'NORMAL'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    closed_at timestamp with time zone,
    assigned_to uuid,
    CONSTRAINT support_tickets_priority_check CHECK ((priority = ANY (ARRAY['LOW'::text, 'NORMAL'::text, 'HIGH'::text, 'URGENT'::text]))),
    CONSTRAINT support_tickets_status_check CHECK ((status = ANY (ARRAY['OPEN'::text, 'IN_PROGRESS'::text, 'WAITING_USER'::text, 'RESOLVED'::text, 'CLOSED'::text])))
);
ALTER TABLE ONLY public.support_tickets FORCE ROW LEVEL SECURITY;

alter table public.ad_products ADD CONSTRAINT ad_products_code_key UNIQUE (code);
alter table public.ad_products ADD CONSTRAINT ad_products_pkey PRIMARY KEY (id);
alter table public.business_admin_audit_log ADD CONSTRAINT business_admin_audit_log_pkey PRIMARY KEY (id);
alter table public.business_categories ADD CONSTRAINT business_categories_name_key UNIQUE (name);
alter table public.business_categories ADD CONSTRAINT business_categories_pkey PRIMARY KEY (id);
alter table public.business_categories ADD CONSTRAINT business_categories_slug_key UNIQUE (slug);
alter table public.business_members ADD CONSTRAINT business_members_business_id_user_id_key UNIQUE (business_id, user_id);
alter table public.business_members ADD CONSTRAINT business_members_pkey PRIMARY KEY (id);
alter table public.businesses ADD CONSTRAINT businesses_pkey PRIMARY KEY (id);
alter table public.businesses ADD CONSTRAINT businesses_slug_key UNIQUE (slug);
alter table public.commerce_order_events ADD CONSTRAINT commerce_order_events_pkey PRIMARY KEY (id);
alter table public.commerce_order_items ADD CONSTRAINT commerce_order_items_pkey PRIMARY KEY (id);
alter table public.commerce_orders ADD CONSTRAINT commerce_orders_pkey PRIMARY KEY (id);
alter table public.contact_messages ADD CONSTRAINT contact_messages_pkey PRIMARY KEY (id);
alter table public.credit_packages ADD CONSTRAINT credit_packages_code_key UNIQUE (code);
alter table public.credit_packages ADD CONSTRAINT credit_packages_pkey PRIMARY KEY (id);
alter table public.listing_categories ADD CONSTRAINT listing_categories_name_key UNIQUE (name);
alter table public.listing_categories ADD CONSTRAINT listing_categories_pkey PRIMARY KEY (id);
alter table public.listing_categories ADD CONSTRAINT listing_categories_slug_key UNIQUE (slug);
alter table public.listing_moderation_events ADD CONSTRAINT listing_moderation_events_pkey PRIMARY KEY (id);
alter table public.listings ADD CONSTRAINT listings_pkey PRIMARY KEY (id);
alter table public.listings ADD CONSTRAINT listings_slug_key UNIQUE (slug);
alter table public.notification_delivery_failures ADD CONSTRAINT notification_delivery_failures_pkey PRIMARY KEY (id);
alter table public.notifications ADD CONSTRAINT notifications_pkey PRIMARY KEY (id);
alter table public.opportunities ADD CONSTRAINT opportunities_pkey PRIMARY KEY (id);
alter table public.opportunities ADD CONSTRAINT opportunities_slug_key UNIQUE (slug);
alter table public.opportunity_application_events ADD CONSTRAINT opportunity_application_events_pkey PRIMARY KEY (id);
alter table public.opportunity_applications ADD CONSTRAINT opportunity_applications_opportunity_id_applicant_user_id_key UNIQUE (opportunity_id, applicant_user_id);
alter table public.opportunity_applications ADD CONSTRAINT opportunity_applications_pkey PRIMARY KEY (id);
alter table public.opportunity_events ADD CONSTRAINT opportunity_events_pkey PRIMARY KEY (id);
alter table public.partner_ad_products ADD CONSTRAINT partner_ad_products_code_key UNIQUE (code);
alter table public.partner_ad_products ADD CONSTRAINT partner_ad_products_pkey PRIMARY KEY (id);
alter table public.platform_members ADD CONSTRAINT platform_members_pkey PRIMARY KEY (user_id);
alter table public.platform_plans ADD CONSTRAINT platform_plans_code_key UNIQUE (code);
alter table public.platform_plans ADD CONSTRAINT platform_plans_pkey PRIMARY KEY (id);
alter table public.platform_services ADD CONSTRAINT platform_services_pkey PRIMARY KEY (id);
alter table public.platform_services ADD CONSTRAINT platform_services_slug_key UNIQUE (slug);
alter table public.profiles ADD CONSTRAINT profiles_pkey PRIMARY KEY (id);
alter table public.support_messages ADD CONSTRAINT support_messages_pkey PRIMARY KEY (id);
alter table public.support_ticket_events ADD CONSTRAINT support_ticket_events_pkey PRIMARY KEY (id);
alter table public.support_tickets ADD CONSTRAINT support_tickets_pkey PRIMARY KEY (id);
alter table public.listings add constraint listings_category_id_fkey foreign key(category_id) references public.listing_categories(id) on delete set null;

do $rls$
declare t record;
begin
  for t in select tablename from pg_tables where schemaname='public' loop
    execute format('alter table public.%I enable row level security',t.tablename);
    execute format('grant select,insert,update,delete on public.%I to anon,authenticated,service_role',t.tablename);
  end loop;
end;
$rls$;
create function public.is_super_admin() returns boolean language sql stable security definer set search_path=pg_catalog,public,pg_temp
as $$select exists(select 1 from public.platform_members where user_id=auth.uid() and active and role='super_admin')$$;
create function public.record_notification_delivery_failure(p_source_module text,p_source_function text,p_resource_type text,p_resource_id uuid,p_sqlstate text)
returns void language sql security definer set search_path=pg_catalog,public,pg_temp
as $$insert into public.notification_delivery_failures(source_module,source_function,resource_type,resource_id,sqlstate_code) values(p_source_module,p_source_function,p_resource_type,p_resource_id,p_sqlstate)$$;
create policy "applicant reads own application" on public.opportunity_applications for select to authenticated using(applicant_user_id=auth.uid());
create policy "published opportunities are readable" on public.opportunities for select to anon,authenticated using(status='PUBLISHED' or owner_id=auth.uid());
create policy "active services are readable" on public.platform_services for select to anon,authenticated using(active);
create policy "public businesses are readable" on public.businesses for select to anon,authenticated using((is_public and archived_at is null) or owner_id=auth.uid());
