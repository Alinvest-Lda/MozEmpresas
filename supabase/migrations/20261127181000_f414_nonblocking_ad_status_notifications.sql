-- F4.14: business advertising status notifications are best-effort.
-- Partner campaign status notifications are already owned by the canonical
-- partner_ad_campaign_status_notification trigger; do not add a second writer.
create or replace function public.notify_business_promotion_status_change_f414()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public,pg_temp
as $function$
declare
  v_title text;
  v_body text;
begin
  if tg_op<>'UPDATE' or new.status is not distinct from old.status then
    return new;
  end if;

  v_title:=case new.status::text
    when 'ACTIVE' then 'Campanha publicitária activada'
    when 'PAUSED' then 'Campanha publicitária pausada'
    when 'EXPIRED' then 'Campanha publicitária expirada'
    else 'Campanha publicitária cancelada'
  end;
  v_body:='A campanha "'||left(new.title,120)||'" passou para o estado "'||lower(new.status::text)||'".';

  begin
    insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
    select recipients.user_id,'ADVERTISING',v_title,v_body,'BUSINESS_PROMOTION',new.id
    from (
      select b.owner_id as user_id from public.businesses b where b.id=new.business_id
      union
      select bm.user_id from public.business_members bm
      where bm.business_id=new.business_id and bm.role in ('owner','admin','operator')
    ) recipients
    where recipients.user_id is not null;
  exception when others then
    begin
      perform public.record_notification_delivery_failure(
        'advertising','notify_business_promotion_status_change_f414',
        'BUSINESS_PROMOTION',new.id,SQLSTATE
      );
    exception when others then
      raise warning 'F414 notification and failure-ledger writes failed for promotion %: %',new.id,SQLSTATE;
    end;
  end;

  return new;
end;
$function$;

do $migration$
begin
  if to_regclass('public.business_promotions') is null then
    raise exception 'F414_BUSINESS_PROMOTIONS_TABLE_MISSING';
  end if;
  if to_regclass('public.notifications') is null then
    raise exception 'F414_NOTIFICATIONS_TABLE_MISSING';
  end if;
  if not exists (
    select 1 from pg_trigger t
    join pg_class c on c.oid=t.tgrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='business_promotions'
      and t.tgname='business_promotion_status_notification_f414'
      and not t.tgisinternal
  ) then
    create trigger business_promotion_status_notification_f414
      after update of status on public.business_promotions
      for each row execute function public.notify_business_promotion_status_change_f414();
  end if;
end
$migration$;

revoke all on function public.notify_business_promotion_status_change_f414() from public,anon,authenticated;
