\set ON_ERROR_STOP on
set role authenticated;
select set_config('request.jwt.claim.sub','50000000-0000-4000-8000-000000000001',false);

insert into public.business_buyer_interests(business_id,category_id,location,listing_type)
values('50000000-0000-4000-8000-000000000001',null,'Maputo',null);

do $duplicate$
begin
  begin
    insert into public.business_buyer_interests(business_id,category_id,location,listing_type)
    values('50000000-0000-4000-8000-000000000001',null,'Maputo',null);
    raise exception 'ASSERTION_FAILED: duplicate nullable buyer interest was accepted';
  exception when unique_violation then null;
  end;
end
$duplicate$;

insert into public.business_buyer_interests(business_id,category_id,location,listing_type)
values('50000000-0000-4000-8000-000000000001',null,'Matola',null);

do $assertions$
begin
  if (select count(*) from public.business_buyer_interests) <> 2 then
    raise exception 'ASSERTION_FAILED: null-safe buyer interest identity is incorrect';
  end if;
  if has_table_privilege('authenticated','public.business_buyer_interests','UPDATE') then
    raise exception 'ASSERTION_FAILED: buyer interest UPDATE privilege is still granted';
  end if;
end
$assertions$;
reset role;
