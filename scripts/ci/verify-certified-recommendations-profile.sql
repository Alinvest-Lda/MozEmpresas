-- Run after the migration in the same isolated transaction.
create temp table recommendation_test_state(key text primary key, id uuid, version integer, token text);
grant all on recommendation_test_state to authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
select set_config('request.jwt.claim.email','beneficiary@example.test',false);
set role authenticated;
do $trust_read$
begin
  if (select count(*) from public.business_special_tags where business_id='20000000-0000-4000-8000-000000000001' and tag_key='certified' and status='active') <> 1 then
    raise exception 'Certified business owner cannot read its own trust tag';
  end if;
  if (select count(*) from public.business_special_tags where business_id='20000000-0000-4000-8000-000000000002') <> 0 then
    raise exception 'Business manager can read another business trust tags';
  end if;
end $trust_read$;
insert into recommendation_test_state(key,id)
select 'text_recommendation',public.create_business_recommendation_request(
 '20000000-0000-4000-8000-000000000001',
 '20000000-0000-4000-8000-000000000002',
 null,null,null,
 'Prestação de serviços de consultoria empresarial.',
 'A empresa prestou serviços com qualidade e dentro dos prazos acordados.'
);
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',false);
select set_config('request.jwt.claim.email','recommender@example.test',false);
set role authenticated;
select public.respond_to_business_recommendation(
 (select id from recommendation_test_state where key='text_recommendation'),
 'approve_text',
 'Confirmamos que a empresa prestou serviços com qualidade, profissionalismo e cumprimento dos prazos acordados.',
 null,true
);
do $text_consent$
begin
  if not (select share_in_capability_profile from public.business_recommendations
      where id=(select id from recommendation_test_state where key='text_recommendation')) then
    raise exception 'Explicit text recommendation sharing consent was not stored';
  end if;
end $text_consent$;
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
set role authenticated;
insert into recommendation_test_state(key,id)
select 'repeat_request',public.create_business_recommendation_request(
 '20000000-0000-4000-8000-000000000001',
 '20000000-0000-4000-8000-000000000002',
 null,null,null,'',null
);
do $repeat_request$
begin
  if (select id from recommendation_test_state where key='repeat_request') <>
     (select id from recommendation_test_state where key='text_recommendation') then
    raise exception 'Repeat request created a second recommendation instead of reusing the approved one';
  end if;
  if (select count(*) from public.business_recommendation_events
      where recommendation_id=(select id from recommendation_test_state where key='text_recommendation')
        and event_type='requested') <> 1 then
    raise exception 'Repeat request must not create a second approval workflow';
  end if;
end $repeat_request$;
insert into recommendation_test_state(key,version)
select 'collection_one',approved_version from public.collect_business_recommendation(
 (select id from recommendation_test_state where key='text_recommendation')
);
insert into recommendation_test_state(key,version)
select 'collection_two',approved_version from public.collect_business_recommendation(
 (select id from recommendation_test_state where key='text_recommendation')
);
do $block$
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
end $block$;
insert into recommendation_test_state(key,id,token)
select 'external_recommendation',public.create_business_recommendation_request(
 '20000000-0000-4000-8000-000000000001',null,'recommender@example.test',repeat('c',64),
 now()+interval '1 day','Fornecimento de bens e serviços à empresa.',
 'Texto preliminar sujeito à validação da empresa recomendante.'
),repeat('c',64);
do $block$
begin
  begin
    perform public.respond_to_business_recommendation(
      (select id from recommendation_test_state where key='external_recommendation'),
      'approve_text','Tentativa não autorizada de aprovação pelo beneficiário.',null,false
    );
    raise exception 'Beneficiary approved its own recommendation';
  exception when sqlstate '42501' then null;
  end;
end $block$;
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',false);
select set_config('request.jwt.claim.email','recommender@example.test',false);
set role authenticated;
select public.accept_business_recommendation_invitation(
 repeat('c',64),'20000000-0000-4000-8000-000000000003'
);
select auth.uid() as actor, r.status, r.recommender_business_id, b.owner_id,
  r.id::text=split_part('recommendations/'||r.id::text||'/final-letter.pdf','/',2) as path_matches,
  b.owner_id=auth.uid() as is_owner
from public.business_recommendations r
join public.businesses b on b.id=r.recommender_business_id
where r.id=(select id from recommendation_test_state where key='external_recommendation');
do $upload_permission$
begin
  if not public.can_upload_business_recommendation_document(
    'recommendations/'||(select id::text from recommendation_test_state where key='external_recommendation')||'/final-letter.pdf'
  ) then raise exception 'Recommender upload helper denied the authorised business'; end if;
  begin
    perform public.respond_to_business_recommendation(
      (select id from recommendation_test_state where key='external_recommendation'),
      'approve_text',repeat('A',12001),null,false
    );
    raise exception 'Overlong approved recommendation text was accepted';
  exception when sqlstate '22023' then null;
  end;
end $upload_permission$;
insert into storage.objects(bucket_id,name) values (
 'business-recommendations',
 'recommendations/'||(select id::text from recommendation_test_state where key='external_recommendation')||'/final-letter.pdf'
);
select public.respond_to_business_recommendation(
 (select id from recommendation_test_state where key='external_recommendation'),
 'upload_document',null,
 'recommendations/'||(select id::text from recommendation_test_state where key='external_recommendation')||'/final-letter.pdf',false
);
do $block$
begin
  if (select share_in_capability_profile from public.business_recommendations
      where id=(select id from recommendation_test_state where key='external_recommendation')) then
    raise exception 'Uploaded PDF must not be exposed in the text-only profile snapshot';
  end if;
end $block$;
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
set role authenticated;
select approved_document_path from public.collect_business_recommendation(
 (select id from recommendation_test_state where key='external_recommendation')
);
do $block$
begin
  if not exists(select 1 from storage.objects where bucket_id='business-recommendations'
    and name='recommendations/'||(select id::text from recommendation_test_state where key='external_recommendation')||'/final-letter.pdf') then
    raise exception 'Approved document is not visible to the beneficiary party';
  end if;
end $block$;

insert into recommendation_test_state(key,id,token)
select 'profile_share',public.create_business_capability_profile_share(
 '20000000-0000-4000-8000-000000000001',repeat('a',64),null
),repeat('a',64);
reset role;
set role anon;
do $block$
declare v jsonb;
begin
  v:=public.read_business_capability_profile_share(repeat('a',64));
  if v is null or v->>'business_name'<>'Empresa Certificada' then
    raise exception 'Anonymous token access did not return the shared snapshot';
  end if;
  if v::text ~* '"owner"' then raise exception 'Owner metadata leaked into the profile snapshot'; end if;
  if jsonb_array_length(v->'recommendations') <> 1
    or v->'recommendations'->0->>'issuer' <> 'Empresa Recomendante' then
    raise exception 'Only explicitly shared text recommendations should appear in the profile';
  end if;
end $block$;
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',false);
set role authenticated;
select public.revoke_business_recommendation(
  (select id from recommendation_test_state where key='text_recommendation'),
  'A empresa emissora retirou a autorização de divulgação.'
);
reset role;
set role anon;
do $block$
declare v jsonb;
begin
  v:=public.read_business_capability_profile_share(repeat('a',64));
  if v is null or jsonb_array_length(v->'recommendations') <> 0 then
    raise exception 'Revoked recommendation remained visible through an existing share link';
  end if;
end $block$;
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
set role authenticated;
reset role;
set role anon;
do $block$
begin
  if exists (select 1 from storage.objects where bucket_id='business-recommendations') then
    raise exception 'Anonymous role can read private recommendation documents';
  end if;
end $block$;
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
set role authenticated;
do $block$
begin
  if (select count(*) from public.business_capability_profile_share_events
      where share_id=(select id from recommendation_test_state where key='profile_share')
        and event_type='created') <> 1 then
    raise exception 'Profile share creation was not audited';
  end if;
  if (select count(*) from public.business_capability_profile_share_events
      where share_id=(select id from recommendation_test_state where key='profile_share')
        and event_type='accessed') <> 2 then
    raise exception 'Profile share access was not audited exactly once';
  end if;
end $block$;
select public.revoke_business_capability_profile_share(
  (select id from recommendation_test_state where key='profile_share')
);
do $block$
begin
  if (select count(*) from public.business_capability_profile_share_events
      where share_id=(select id from recommendation_test_state where key='profile_share')
        and event_type='revoked') <> 1 then
    raise exception 'Profile share revocation was not audited';
  end if;
end $block$;
reset role;
set role anon;
do $block$
begin
  if public.read_business_capability_profile_share(repeat('a',64)) is not null then
    raise exception 'Revoked profile share is still accessible';
  end if;
end $block$;
reset role;
