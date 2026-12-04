-- B8-T07/T08: durable, privacy-safe evidence for best-effort in-app notification failures.
create table if not exists public.notification_delivery_failures (
  id uuid primary key default gen_random_uuid(),
  source_module text not null check (length(source_module) between 1 and 80),
  source_function text not null check (length(source_function) between 1 and 120),
  resource_type text not null check (length(resource_type) between 1 and 80),
  resource_id uuid not null,
  sqlstate_code text not null check (sqlstate_code ~ '^[0-9A-Z]{5}$'),
  occurred_at timestamptz not null default now(),
  acknowledged_at timestamptz,
  acknowledged_by uuid references auth.users(id) on delete set null,
  acknowledgement_note text,
  constraint notification_delivery_failure_ack_pair check (
    (acknowledged_at is null and acknowledged_by is null and acknowledgement_note is null)
    or (acknowledged_at is not null and acknowledged_by is not null
      and length(trim(coalesce(acknowledgement_note,''))) between 8 and 500)
  )
);
create index if not exists notification_delivery_failures_open_idx
  on public.notification_delivery_failures(occurred_at desc)
  where acknowledged_at is null;
create index if not exists notification_delivery_failures_resource_idx
  on public.notification_delivery_failures(resource_type,resource_id,occurred_at desc);

alter table public.notification_delivery_failures enable row level security;
revoke all on public.notification_delivery_failures from public,anon,authenticated;
grant select on public.notification_delivery_failures to authenticated;
create policy "Super Admins review notification delivery failures"
on public.notification_delivery_failures for select to authenticated
using (public.is_super_admin());

create or replace function public.record_notification_delivery_failure(
  p_source_module text,
  p_source_function text,
  p_resource_type text,
  p_resource_id uuid,
  p_sqlstate text
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
begin
  if p_resource_id is null or p_sqlstate is null or p_sqlstate !~ '^[0-9A-Z]{5}
$function$;
revoke all on function public.record_notification_delivery_failure(text,text,text,uuid,text) from public,anon,authenticated,service_role;

create or replace function public.admin_acknowledge_notification_delivery_failure(
  p_failure_id uuid,
  p_note text
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
begin
  if auth.uid() is null or not public.is_super_admin() then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  if p_failure_id is null or length(trim(coalesce(p_note,''))) < 8 or length(trim(p_note)) > 500 then
    raise exception 'INVALID_NOTIFICATION_FAILURE_ACKNOWLEDGEMENT';
  end if;
  update public.notification_delivery_failures
  set acknowledged_at=now(), acknowledged_by=auth.uid(), acknowledgement_note=trim(p_note)
  where id=p_failure_id and acknowledged_at is null;
  if not found then raise exception 'NOTIFICATION_FAILURE_NOT_FOUND_OR_ALREADY_ACKNOWLEDGED'; end if;
end;
$function$;
revoke all on function public.admin_acknowledge_notification_delivery_failure(uuid,text) from public,anon;
grant execute on function public.admin_acknowledge_notification_delivery_failure(uuid,text) to authenticated;

do $migration$
declare
  v_definition text;
  v_old text;
  v_new text;
begin
  select pg_get_functiondef('public.fail_mpesa_partner_ad_payment(text,text,numeric,text)'::regprocedure) into v_definition;
  v_old:=$old$  exception when others then
    raise warning 'F404 notification failed for campaign %: %',v_order.campaign_id,sqlerrm;
  end;$old$;
  v_new:=$new$  exception when others then
    perform public.record_notification_delivery_failure('PARTNER_ADVERTISING','fail_mpesa_partner_ad_payment','PARTNER_AD_CAMPAIGN',v_order.campaign_id,SQLSTATE);
    raise warning 'F404 notification failed for campaign % (SQLSTATE %)',v_order.campaign_id,SQLSTATE;
  end;$new$;
  if position(v_old in v_definition)=0 then raise exception 'B8_T07_F404_ANCHOR_NOT_FOUND'; end if;
  v_definition:=replace(v_definition,v_old,v_new);
  execute v_definition;

  select pg_get_functiondef('public.admin_confirm_business_promotion_mpesa_payment(uuid,text,numeric,text)'::regprocedure) into v_definition;
  v_old:=$old$  exception when others then
    raise warning 'F413 business payment notification failed for promotion %: %',v_promotion.id,sqlerrm;
  end;$old$;
  v_new:=$new$  exception when others then
    perform public.record_notification_delivery_failure('BUSINESS_ADVERTISING','admin_confirm_business_promotion_mpesa_payment','BUSINESS_PROMOTION',v_promotion.id,SQLSTATE);
    raise warning 'F413 business payment notification failed for promotion % (SQLSTATE %)',v_promotion.id,SQLSTATE;
  end;$new$;
  if position(v_old in v_definition)=0 then raise exception 'B8_T07_F413_ANCHOR_NOT_FOUND'; end if;
  v_definition:=replace(v_definition,v_old,v_new);
  execute v_definition;

  select pg_get_functiondef('public.capture_advertising_admin_status_event()'::regprocedure) into v_definition;
  v_old:=$old$      exception when others then
        raise warning 'F414 business status notification failed for promotion %: %',new.id,sqlerrm;
      end;$old$;
  v_new:=$new$      exception when others then
        perform public.record_notification_delivery_failure('BUSINESS_ADVERTISING','capture_advertising_admin_status_event','BUSINESS_PROMOTION',new.id,SQLSTATE);
        raise warning 'F414 business status notification failed for promotion % (SQLSTATE %)',new.id,SQLSTATE;
      end;$new$;
  if position(v_old in v_definition)=0 then raise exception 'B8_T07_F414_BUSINESS_ANCHOR_NOT_FOUND'; end if;
  v_definition:=replace(v_definition,v_old,v_new);
  execute v_definition;

  select pg_get_functiondef('public.record_partner_ad_campaign_status_event()'::regprocedure) into v_definition;
  v_old:=$old$      exception when others then
        raise warning 'F414 partner status notification failed for campaign %: %',new.id,sqlerrm;
      end;$old$;
  v_new:=$new$      exception when others then
        perform public.record_notification_delivery_failure('PARTNER_ADVERTISING','record_partner_ad_campaign_status_event','PARTNER_AD_CAMPAIGN',new.id,SQLSTATE);
        raise warning 'F414 partner status notification failed for campaign % (SQLSTATE %)',new.id,SQLSTATE;
      end;$new$;
  if position(v_old in v_definition)=0 then raise exception 'B8_T07_F414_PARTNER_ANCHOR_NOT_FOUND'; end if;
  v_definition:=replace(v_definition,v_old,v_new);
  execute v_definition;
end
$migration$;
 then
    raise exception 'INVALID_NOTIFICATION_FAILURE_CONTEXT';
  end if;
  insert into public.notification_delivery_failures(
    source_module,source_function,resource_type,resource_id,sqlstate_code
  ) values (
    left(coalesce(nullif(trim(p_source_module),''),'unknown'),80),
    left(coalesce(nullif(trim(p_source_function),''),'unknown'),120),
    left(coalesce(nullif(trim(p_resource_type),''),'UNKNOWN'),80),
    p_resource_id,p_sqlstate
  );
exception when others then
  -- Failure telemetry must never reverse the payment/status transition it observes.
  raise warning 'B8 notification failure ledger write failed (SQLSTATE %)',SQLSTATE;
end;
$function$;
revoke all on function public.record_notification_delivery_failure(text,text,text,uuid,text) from public,anon,authenticated,service_role;

create or replace function public.admin_acknowledge_notification_delivery_failure(
  p_failure_id uuid,
  p_note text
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
begin
  if auth.uid() is null or not public.is_super_admin() then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  if p_failure_id is null or length(trim(coalesce(p_note,''))) < 8 or length(trim(p_note)) > 500 then
    raise exception 'INVALID_NOTIFICATION_FAILURE_ACKNOWLEDGEMENT';
  end if;
  update public.notification_delivery_failures
  set acknowledged_at=now(), acknowledged_by=auth.uid(), acknowledgement_note=trim(p_note)
  where id=p_failure_id and acknowledged_at is null;
  if not found then raise exception 'NOTIFICATION_FAILURE_NOT_FOUND_OR_ALREADY_ACKNOWLEDGED'; end if;
end;
$function$;
revoke all on function public.admin_acknowledge_notification_delivery_failure(uuid,text) from public,anon;
grant execute on function public.admin_acknowledge_notification_delivery_failure(uuid,text) to authenticated;

do $migration$
declare
  v_definition text;
  v_old text;
  v_new text;
begin
  select pg_get_functiondef('public.fail_mpesa_partner_ad_payment(text,text,numeric,text)'::regprocedure) into v_definition;
  v_old:=$old$  exception when others then
    raise warning 'F404 notification failed for campaign %: %',v_order.campaign_id,sqlerrm;
  end;$old$;
  v_new:=$new$  exception when others then
    perform public.record_notification_delivery_failure('PARTNER_ADVERTISING','fail_mpesa_partner_ad_payment','PARTNER_AD_CAMPAIGN',v_order.campaign_id,SQLSTATE);
    raise warning 'F404 notification failed for campaign % (SQLSTATE %)',v_order.campaign_id,SQLSTATE;
  end;$new$;
  if position(v_old in v_definition)=0 then raise exception 'B8_T07_F404_ANCHOR_NOT_FOUND'; end if;
  v_definition:=replace(v_definition,v_old,v_new);
  execute v_definition;

  select pg_get_functiondef('public.admin_confirm_business_promotion_mpesa_payment(uuid,text,numeric,text)'::regprocedure) into v_definition;
  v_old:=$old$  exception when others then
    raise warning 'F413 business payment notification failed for promotion %: %',v_promotion.id,sqlerrm;
  end;$old$;
  v_new:=$new$  exception when others then
    perform public.record_notification_delivery_failure('BUSINESS_ADVERTISING','admin_confirm_business_promotion_mpesa_payment','BUSINESS_PROMOTION',v_promotion.id,SQLSTATE);
    raise warning 'F413 business payment notification failed for promotion % (SQLSTATE %)',v_promotion.id,SQLSTATE;
  end;$new$;
  if position(v_old in v_definition)=0 then raise exception 'B8_T07_F413_ANCHOR_NOT_FOUND'; end if;
  v_definition:=replace(v_definition,v_old,v_new);
  execute v_definition;

  select pg_get_functiondef('public.capture_advertising_admin_status_event()'::regprocedure) into v_definition;
  v_old:=$old$      exception when others then
        raise warning 'F414 business status notification failed for promotion %: %',new.id,sqlerrm;
      end;$old$;
  v_new:=$new$      exception when others then
        perform public.record_notification_delivery_failure('BUSINESS_ADVERTISING','capture_advertising_admin_status_event','BUSINESS_PROMOTION',new.id,SQLSTATE);
        raise warning 'F414 business status notification failed for promotion % (SQLSTATE %)',new.id,SQLSTATE;
      end;$new$;
  if position(v_old in v_definition)=0 then raise exception 'B8_T07_F414_BUSINESS_ANCHOR_NOT_FOUND'; end if;
  v_definition:=replace(v_definition,v_old,v_new);
  execute v_definition;

  select pg_get_functiondef('public.record_partner_ad_campaign_status_event()'::regprocedure) into v_definition;
  v_old:=$old$      exception when others then
        raise warning 'F414 partner status notification failed for campaign %: %',new.id,sqlerrm;
      end;$old$;
  v_new:=$new$      exception when others then
        perform public.record_notification_delivery_failure('PARTNER_ADVERTISING','record_partner_ad_campaign_status_event','PARTNER_AD_CAMPAIGN',new.id,SQLSTATE);
        raise warning 'F414 partner status notification failed for campaign % (SQLSTATE %)',new.id,SQLSTATE;
      end;$new$;
  if position(v_old in v_definition)=0 then raise exception 'B8_T07_F414_PARTNER_ANCHOR_NOT_FOUND'; end if;
  v_definition:=replace(v_definition,v_old,v_new);
  execute v_definition;
end
$migration$;
