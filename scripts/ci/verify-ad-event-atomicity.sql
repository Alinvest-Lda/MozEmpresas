-- Verify atomic eligibility, impression-before-click and deduplication.
set role service_role;
select public.record_ad_delivery_event_f370(
  'visitor-000000000010',null,'business','78000000-0000-4000-8000-000000000001',
  'HOME','HERO','IMPRESSION','{"source":"service-role-e2e"}'
);
reset role;

do $verify$
declare
  v boolean;
  v_count integer;
begin
  if not has_function_privilege('service_role','public.record_ad_delivery_event_f370(text,uuid,text,uuid,text,text,text,jsonb)','EXECUTE')
     or has_function_privilege('authenticated','public.record_ad_delivery_event_f370(text,uuid,text,uuid,text,text,text,jsonb)','EXECUTE')
     or has_function_privilege('anon','public.record_ad_delivery_event_f370(text,uuid,text,uuid,text,text,text,jsonb)','EXECUTE') then
    raise exception 'Ad delivery event RPC grants are not server-only';
  end if;

  -- First impression is persisted; a repeat within five minutes is deduplicated.
  v:=public.record_ad_delivery_event_f370('visitor-000000000001',null,'business','78000000-0000-4000-8000-000000000001','HOME','HERO','IMPRESSION','{"source":"ci"}');
  if v is distinct from true then raise exception 'First impression was not recorded'; end if;
  v:=public.record_ad_delivery_event_f370('visitor-000000000001',null,'business','78000000-0000-4000-8000-000000000001','HOME','HERO','IMPRESSION','{}');
  if v is distinct from false then raise exception 'Duplicate impression was not suppressed'; end if;

  -- Click requires a recent impression and only one click per 30-second window.
  v:=public.record_ad_delivery_event_f370('visitor-000000000001',null,'business','78000000-0000-4000-8000-000000000001','HOME','HERO','CLICK','{}');
  if v is distinct from true then raise exception 'Click after impression was not recorded'; end if;
  v:=public.record_ad_delivery_event_f370('visitor-000000000001',null,'business','78000000-0000-4000-8000-000000000001','HOME','HERO','CLICK','{}');
  if v is distinct from false then raise exception 'Duplicate click was not suppressed'; end if;

  begin
    perform public.record_ad_delivery_event_f370('visitor-000000000002',null,'business','78000000-0000-4000-8000-000000000001','HOME','HERO','CLICK','{}');
    raise exception 'Click without impression unexpectedly succeeded';
  exception when check_violation then
    if sqlerrm not like '%AD_CLICK_WITHOUT_IMPRESSION%' then raise; end if;
  end;

  -- Eligibility is checked in the same transaction as persistence.
  foreach v_count in array array[2,3] loop
    begin
      perform public.record_ad_delivery_event_f370('visitor-000000000003',null,'business',
        case when v_count=2 then '78000000-0000-4000-8000-000000000002'::uuid else '78000000-0000-4000-8000-000000000003'::uuid end,
        'HOME','HERO','IMPRESSION','{}');
      raise exception 'Inactive or expired campaign unexpectedly accepted';
    exception when check_violation then
      if sqlerrm not like '%AD_CAMPAIGN_NOT_ELIGIBLE%' then raise; end if;
    end;
  end loop;

  begin
    perform public.record_ad_delivery_event_f370('visitor-000000000004',null,'business','78000000-0000-4000-8000-000000000004','HOME','HERO','IMPRESSION','{}');
    raise exception 'Surface/slot mismatch unexpectedly accepted';
  exception when check_violation then
    if sqlerrm not like '%AD_CAMPAIGN_NOT_ELIGIBLE%' then raise; end if;
  end;

  -- Partner Marketplace/EXCLUSIVE is a valid canonical pair.
  v:=public.record_ad_delivery_event_f370('visitor-000000000005',null,'partner','78100000-0000-4000-8000-000000000001','MARKETPLACE','EXCLUSIVE','IMPRESSION','{}');
  if v is distinct from true then raise exception 'Eligible partner impression was not recorded'; end if;
  begin
    perform public.record_ad_delivery_event_f370('visitor-000000000006',null,'partner','78100000-0000-4000-8000-000000000002','DIRECTORY','EXCLUSIVE','IMPRESSION','{}');
    raise exception 'Non-canonical partner surface/slot pair unexpectedly accepted';
  exception when others then
    if sqlerrm<>'INVALID_AD_DELIVERY_EVENT' and sqlerrm not like '%AD_CAMPAIGN_NOT_ELIGIBLE%' then raise; end if;
  end;
  select count(*) into v_count from public.get_ad_decision('visitor-000000000007',null,'DIRECTORY','EXCLUSIVE','{}');
  if v_count<>0 then raise exception 'Decision RPC returned an invalid DIRECTORY/EXCLUSIVE placement'; end if;
  select count(*) into v_count from public.get_ad_decision('visitor-000000000008',null,'MARKETPLACE','EXCLUSIVE','{}');
  if v_count<>1 then raise exception 'Decision RPC rejected a valid MARKETPLACE/EXCLUSIVE partner placement'; end if;
  -- Attribution survives an anonymous impression followed by an authenticated click.
  v:=public.record_ad_delivery_event_f370(
    'visitor-000000000009',null,'business',
    '78000000-0000-4000-8000-000000000001','HOME','HERO','IMPRESSION','{"phase":"anonymous"}'
  );
  if v is distinct from true then raise exception 'Anonymous impression was not recorded'; end if;
  v:=public.record_ad_delivery_event_f370(
    'visitor-000000000009','78200000-0000-4000-8000-000000000001','business',
    '78000000-0000-4000-8000-000000000001','HOME','HERO','CLICK','{"phase":"authenticated"}'
  );
  if v is distinct from true then raise exception 'Authenticated click was not recorded'; end if;
  if not exists(
    select 1 from public.ad_delivery_events
    where visitor_key='visitor-000000000009' and event_type='CLICK'
      and user_id='78200000-0000-4000-8000-000000000001'
  ) then
    raise exception 'Authenticated user attribution was not persisted on click';
  end if;

  select count(*) into v_count from public.ad_delivery_events;
  if v_count<>6 then raise exception 'Unexpected persisted event count: %',v_count; end if;
end
$verify$;
