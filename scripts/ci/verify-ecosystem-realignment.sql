-- Access rules after the partner portal was retired and professionals became discoverable.
\set ON_ERROR_STOP on
begin;
insert into auth.users(id,email) select ('e0000000-0000-4000-8000-00000000000'||n)::uuid,'eco'||n||'@example.test' from generate_series(1,6) n;
insert into public.profiles(id,full_name,location) select ('e0000000-0000-4000-8000-00000000000'||n)::uuid,'Pessoa '||n,'Beira' from generate_series(1,6) n
  on conflict(id) do update set full_name=excluded.full_name,location=excluded.location;
insert into public.businesses(id,owner_id,name,slug,is_public) values('e1000000-0000-4000-8000-000000000001','e0000000-0000-4000-8000-000000000003','Empresa Eco','empresa-eco',true);
insert into public.business_members(business_id,user_id,role) values('e1000000-0000-4000-8000-000000000001','e0000000-0000-4000-8000-000000000001','operator');
insert into public.professional_profiles(user_id,headline,skills,visibility,business_id) values
  ('e0000000-0000-4000-8000-000000000001','Web','{100%_ecologia}','WEB','e1000000-0000-4000-8000-000000000001'),
  ('e0000000-0000-4000-8000-000000000002','Contas','{}','PUBLIC',null),
  ('e0000000-0000-4000-8000-000000000003','Ligados','{}','NETWORK',null),
  ('e0000000-0000-4000-8000-000000000004','Privado','{}','PRIVATE',null),
  ('e0000000-0000-4000-8000-000000000005','Suspenso','{}','WEB',null);
update public.profiles set account_status='INACTIVE' where id='e0000000-0000-4000-8000-000000000005';
insert into public.opportunities(id,owner_id,title,slug,type,status,description) values
  ('e2000000-0000-4000-8000-000000000001','e0000000-0000-4000-8000-000000000001','Rascunho','eco-rascunho','FUNDING','DRAFT','Descrição de ensaio'),
  ('e2000000-0000-4000-8000-000000000002','e0000000-0000-4000-8000-000000000001','Publicada','eco-publicada','FUNDING','PUBLISHED','Descrição de ensaio');
insert into public.opportunity_applications(opportunity_id,applicant_user_id) values('e2000000-0000-4000-8000-000000000002','e0000000-0000-4000-8000-000000000002');

create schema eco_test;
create function eco_test.sign_in(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claim.sub',coalesce(p_user::text,''),true),
    set_config('request.jwt.claims',case when p_user is null then '{"role":"anon"}' else json_build_object('role','authenticated','sub',p_user)::text end,true); select null::void $$;
grant usage on schema eco_test to anon,authenticated;
create function eco_test.expect(p_label text,p_actual bigint,p_expected bigint) returns void language plpgsql as $$
begin if p_actual is distinct from p_expected then raise exception 'TEST: % (% instead of %)',p_label,p_actual,p_expected; end if; end $$;

-- A visitor finds only who chose the web; wildcards are plain characters.
set local role anon; select eco_test.sign_in(null);
select eco_test.expect('visitor sees only web profiles',(select count(*) from public.public_professionals() where full_name like 'Pessoa%'),1);
select eco_test.expect('visitor searches by skill',(select count(*) from public.public_professionals('100%_eco') where full_name like 'Pessoa%'),1);
select eco_test.expect('wildcards do not match everything',(select count(*) from public.public_professionals('_____') where full_name like 'Pessoa%'),0);
select eco_test.expect('company page lists its people',(select count(*) from public.public_professionals(null,'e1000000-0000-4000-8000-000000000001') where business_slug='empresa-eco'),1);
select eco_test.expect('private profile stays closed by id',(select count(*) from public.public_professionals(null,null,'e0000000-0000-4000-8000-000000000004')),0);
select eco_test.expect('signed-in-only profile stays closed by id',(select count(*) from public.public_professionals(null,null,'e0000000-0000-4000-8000-000000000002')),0);
do $t$ begin
  begin perform 1 from public.professional_profiles limit 1; raise exception 'TEST: visitor read the table'; exception when insufficient_privilege then null; end;
  begin perform public.search_professional_network_f377(); raise exception 'TEST: visitor used the network'; exception when insufficient_privilege then null; end;
end $t$;
select eco_test.expect('visitor sees published only',(select count(*) from public.opportunities where slug like 'eco-%'),1);

-- A signed-in person sees web and signed-in profiles, never private ones.
reset role; set local role authenticated; select eco_test.sign_in('e0000000-0000-4000-8000-000000000006');
select eco_test.expect('network search',(select count(*) from public.search_professional_network_f377() where full_name like 'Pessoa%'),2);
select eco_test.expect('other profiles are reached only through the search',(select count(*) from public.professional_profiles where user_id::text like 'e0000000%'),0);
select eco_test.expect('others drafts stay hidden',(select count(*) from public.opportunities where slug like 'eco-%'),1);
select eco_test.expect('others applications stay hidden',(select count(*) from public.opportunity_applications where opportunity_id='e2000000-0000-4000-8000-000000000002'),0);
insert into public.user_favorites(user_id,entity_type,entity_id,title,href) values('e0000000-0000-4000-8000-000000000006','professional','e0000000-0000-4000-8000-000000000001','Pessoa 1','/profissionais/e0000000-0000-4000-8000-000000000001');
select eco_test.expect('saved person',(select count(*) from public.user_favorites where entity_type='professional'),1);
select eco_test.sign_in('e0000000-0000-4000-8000-000000000001');
select eco_test.expect('saved people are private',(select count(*) from public.user_favorites where entity_type='professional'),0);
select eco_test.expect('owner sees drafts',(select count(*) from public.opportunities where slug like 'eco-%'),2);
select eco_test.sign_in('e0000000-0000-4000-8000-000000000002');
select eco_test.expect('applicant sees own application',(select count(*) from public.opportunity_applications where opportunity_id='e2000000-0000-4000-8000-000000000002'),1);

-- Both people may end a connection; nobody else can, and it closes the profile again.
reset role;
insert into public.professional_connections(id,requester_id,recipient_id,status,responded_at) values('e3000000-0000-4000-8000-000000000001','e0000000-0000-4000-8000-000000000002','e0000000-0000-4000-8000-000000000003','ACCEPTED',now());
set local role authenticated;
select eco_test.sign_in('e0000000-0000-4000-8000-000000000006');
do $t$ begin perform public.end_professional_connection('e3000000-0000-4000-8000-000000000001'); raise exception 'TEST: an outsider ended a connection'; exception when no_data_found then null; end $t$;
select eco_test.sign_in('e0000000-0000-4000-8000-000000000002');
select eco_test.expect('connected profile is found',(select count(*) from public.search_professional_network_f377('Ligados')),1);
select public.end_professional_connection('e3000000-0000-4000-8000-000000000001');
select eco_test.expect('ended connection closes the profile',(select count(*) from public.search_professional_network_f377('Ligados')),0);
do $t$ begin update public.professional_connections set status='ACCEPTED' where id='e3000000-0000-4000-8000-000000000001';
  if found then raise exception 'TEST: an ended connection was reopened'; end if; exception when check_violation then null; end $t$;
select eco_test.expect('people by place',(select count(*) from public.public_professionals(p_location=>'beira') where full_name like 'Pessoa%'),1);
select eco_test.expect('no people elsewhere',(select count(*) from public.public_professionals(p_location=>'Lichinga') where full_name like 'Pessoa%'),0);

-- Skills connect offers, opportunities and people.
reset role;
update public.professional_profiles set skills='{Logística,Compras}' where user_id::text like 'e0000000-%' and visibility<>'WEB';
update public.opportunities set skills='{logística}' where id='e2000000-0000-4000-8000-000000000002';
update public.profiles set location='Tete' where id='e0000000-0000-4000-8000-000000000006';
set local role anon; select eco_test.sign_in(null);
select eco_test.expect('only web profiles are matched',(select count(*) from public.matching_professionals('{logística}')),0);
select eco_test.expect('match ignores case',(select count(*) from public.matching_professionals('{100%_ECOLOGIA}') where cardinality(matched_skills)=1),1);
select eco_test.expect('no skills, no match',(select count(*) from public.matching_professionals('{}')),0);
select eco_test.expect('people of the supplier',(select count(*) from public.matching_professionals('{}','e1000000-0000-4000-8000-000000000001')),1);
do $t$ begin perform public.suggest_professionals(); raise exception 'TEST: a visitor got suggestions'; exception when insufficient_privilege then null; end $t$;
do $t$ begin perform public.professional_connection_history(); raise exception 'TEST: a visitor read history'; exception when insufficient_privilege then null; end $t$;
set local role authenticated;
-- 1 owns the opportunity: 2 has the skill it asks for; 3 and 4 are reserved and stay out.
select eco_test.sign_in('e0000000-0000-4000-8000-000000000001');
select eco_test.expect('suggests who has the needed skill',(select count(*) from public.suggest_professionals() where full_name='Pessoa 2' and needed_skills='{Logística}'),1);
select eco_test.expect('reserved profiles are not suggested',(select count(*) from public.suggest_professionals(12) where full_name in ('Pessoa 3','Pessoa 4','Pessoa 5')),0);
select eco_test.sign_in('e0000000-0000-4000-8000-000000000002');
select eco_test.expect('same place is a reason',(select count(*) from public.suggest_professionals() where full_name='Pessoa 1' and same_location),1);
select eco_test.sign_in('e0000000-0000-4000-8000-000000000006');
select eco_test.expect('nothing in common, no suggestion',(select count(*) from public.suggest_professionals() where full_name like 'Pessoa%'),0);
-- History belongs to both people of the connection and to nobody else.
select eco_test.expect('outsider has no history',(select count(*) from public.professional_connection_history()),0);
select eco_test.sign_in('e0000000-0000-4000-8000-000000000003');
select eco_test.expect('ended connection is in the history',(select count(*) from public.professional_connection_history() where outcome='ENDED' and not requested_by_me and full_name='Pessoa 2'),1);
reset role;
insert into public.professional_connections(requester_id,recipient_id,status) values('e0000000-0000-4000-8000-000000000001','e0000000-0000-4000-8000-000000000002','DECLINED');
set local role authenticated;
select eco_test.sign_in('e0000000-0000-4000-8000-000000000001');
select eco_test.expect('who declined is not suggested again',(select count(*) from public.suggest_professionals() where full_name='Pessoa 2'),0);
-- The supplier's manager can write the skills of an offer.
select eco_test.expect('offer skills are writable',has_column_privilege('public.listings','skills','UPDATE')::int,1);

-- Leaving the company removes the association from every result.
reset role;
delete from public.business_members where business_id='e1000000-0000-4000-8000-000000000001' and user_id='e0000000-0000-4000-8000-000000000001';
select eco_test.expect('former member is not shown',(select count(*) from public.public_professionals(null,'e1000000-0000-4000-8000-000000000001')),0);
select eco_test.expect('no policy or function names the retired portal',
  (select count(*) from pg_policies where concat(qual,with_check) ~ 'current_partner_')+
  (select count(*) from pg_proc where pronamespace='public'::regnamespace and prosrc ~ 'current_partner_(account_id|opportunity_role)'),0);
do $t$ begin raise notice 'ECOSYSTEM_REALIGNMENT_OK'; end $t$;
rollback;
