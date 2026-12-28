-- Run after the migration in the same isolated transaction.
create temp table recommendation_test_state(key text primary key, id uuid, version integer, token text);
grant all on recommendation_test_state to authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claim.email','beneficiary@example.test',true);
set role authenticated;
insert into recommendation_test_state(key,id)
select 'text_recommendation',public.create_business_recommendation_request(
 '20000000-0000-4000-8000-000000000001',
 '20000000-0000-4000-8000-000000000002',
 null,null,null,
 'Prestação de serviços de consultoria empresarial.',
 'A empresa prestou serviços com qualidade e dentro dos prazos acordados.'
);
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',true);
select set_config('request.jwt.claim.email','recommender@example.test',true);
set role authenticated;
select public.respond_to_business_recommendation(
 (select id from recommendation_test_state where key='text_recommendation'),
 'approve_text',
 'Confirmamos que a empresa prestou serviços com qualidade, profissionalismo e cumprimento dos prazos acordados.',
 null
);
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
set role authenticated;
insert into recommendation_test_state(key,version)
select 'collection_one',approved_version from public.collect_business_recommendation(
 (select id from recommendation_test_state where key='text_recommendation')
);
insert into recommendation_test_state(key,version)
select 'collection_two',approved_version from public.collect_business_recommendation(
 (select id from recommendation_test_state where key='text_recommendation')
);
do $$
begin
  if (select version from recommendation_test_state where key='collection_one') <>
     (select version from recommendation_test_state where key='collection_two') then
    raise exception 'Repeat collection changed the approved version';
  end if;
  if (select count(*) from public.business_recommendation_events
      where recommendation_id=(select id from recommendation_test_state where key='text_recommendation')
        and event_type='collected') <> 2 then
    raise exception 'Each repeat collection must be audited';
  end if;
end $$;
insert into recommendation_test_state(key,id,token)
select 'profile_share',public.create_business_capability_profile_share(
 '20000000-0000-4000-8000-000000000001',repeat('a',64),
 jsonb_build_object('business_name','Empresa Certificada','services',jsonb_build_array('Consultoria')),
 null
),repeat('a',64);
reset role;
set role anon;
do $$
declare v jsonb;
begin
  v:=public.read_business_capability_profile_share(repeat('a',64));
  if v is null or v->>'business_name'<>'Empresa Certificada' then
    raise exception 'Anonymous token access did not return the shared snapshot';
  end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
set role authenticated;
do $$
begin
  begin
    perform public.create_business_capability_profile_share(
      '20000000-0000-4000-8000-000000000001',repeat('b',64),
      jsonb_build_object('owner','must never leak'),null
    );
    raise exception 'Owner metadata leak was accepted';
  exception when sqlstate '22023' then null;
  end;
end $$;
reset role;
