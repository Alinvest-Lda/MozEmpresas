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

create function public.get_ad_decision(
 p_visitor_key text,p_user_id uuid,p_surface text,p_slot text,p_context jsonb
) returns table(campaign_source text,campaign_id uuid,title text,headline text,body text,
 image_url text,target_url text,cta_label text,alt_text text,creative_type text,score numeric)
language sql stable security definer set search_path=public,pg_temp
as $function$
 select 'business'::text,bp.id,null::text,null::text,null::text,null::text,null::text,null::text,null::text,null::text,1::numeric
 from public.business_promotions bp
 where p_slot <> 'EXCLUSIVE' and bp.status='ACTIVE' and bp.placement=p_surface and bp.slot=p_slot and bp.starts_at<=now() and bp.ends_at>now()
 union all
 select 'partner'::text,pc.id,null::text,null::text,null::text,null::text,null::text,null::text,null::text,null::text,1::numeric
 from public.partner_ad_campaigns pc
 where pc.status='ACTIVE' and pc.surface=p_surface and pc.slot=p_slot and pc.starts_at<=now() and pc.ends_at>now();
$function$;
insert into public.partner_ad_campaigns values
 ('78100000-0000-4000-8000-000000000002','ACTIVE',now()-interval '1 hour',now()+interval '1 day','DIRECTORY','EXCLUSIVE');
insert into public.business_promotions values
 ('78000000-0000-4000-8000-000000000005','ACTIVE',now()-interval '1 hour',now()+interval '1 day','DIRECTORY','EXCLUSIVE');
