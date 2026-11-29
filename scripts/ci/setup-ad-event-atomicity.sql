-- Isolated schema for F3.70/F3.78 atomic delivery-event persistence.
create role anon;
create role authenticated;
create role service_role;

create table public.business_promotions (
  id uuid primary key,
  status text not null,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  placement text not null,
  slot text not null
);
create table public.partner_ad_campaigns (
  id uuid primary key,
  status text not null,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  surface text not null,
  slot text not null
);
create table public.ad_delivery_events (
  id bigint generated always as identity primary key,
  visitor_key text not null,
  user_id uuid,
  campaign_source text not null,
  campaign_id uuid not null,
  surface text not null,
  slot text not null,
  event_type text not null,
  context jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default clock_timestamp()
);

insert into public.business_promotions values
 ('78000000-0000-4000-8000-000000000001','ACTIVE',now()-interval '1 hour',now()+interval '1 day','HOME','HERO'),
 ('78000000-0000-4000-8000-000000000002','PAUSED',now()-interval '1 hour',now()+interval '1 day','HOME','HERO'),
 ('78000000-0000-4000-8000-000000000003','ACTIVE',now()-interval '2 days',now()-interval '1 day','HOME','HERO'),
 ('78000000-0000-4000-8000-000000000004','ACTIVE',now()-interval '1 hour',now()+interval '1 day','DIRECTORY','FEATURED');
insert into public.partner_ad_campaigns values
 ('78100000-0000-4000-8000-000000000001','ACTIVE',now()-interval '1 hour',now()+interval '1 day','MARKETPLACE','EXCLUSIVE');
