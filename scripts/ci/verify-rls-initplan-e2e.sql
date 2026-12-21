do $verify$
declare v_count integer; v_bad integer;
begin
 select count(*) into v_count from pg_policies
 where schemaname='public' and policyname in (
  'business_contact_interactions_manager_insert','business_contact_interactions_team_read',
  'business_contacts_manager_insert','business_contacts_manager_update','business_contacts_team_read',
  'professional_connections_cancel','professional_connections_read_participant',
  'professional_connections_respond','professional_contact_notes_owner',
  'professional_profiles_insert_own','professional_profiles_read','professional_profiles_update_own'
 );
 if v_count<>12 then raise exception 'Expected 12 reviewed policies after migration, found %',v_count; end if;
 select count(*) into v_bad from pg_policies
 where schemaname='public' and policyname in (
  'business_contact_interactions_manager_insert','business_contact_interactions_team_read',
  'business_contacts_manager_insert','business_contacts_manager_update','business_contacts_team_read',
  'professional_connections_cancel','professional_connections_read_participant',
  'professional_connections_respond','professional_contact_notes_owner',
  'professional_profiles_insert_own','professional_profiles_read','professional_profiles_update_own'
 ) and (
   position('auth.uid()' in regexp_replace(coalesce(qual,''),'\\(\\s*SELECT auth\\.uid\\(\\)\\s+AS uid\\s*\\)','', 'gi'))>0
   or position('auth.uid()' in regexp_replace(coalesce(with_check,''),'\\(\\s*SELECT auth\\.uid\\(\\)\\s+AS uid\\s*\\)','', 'gi'))>0
 );
 if v_bad<>0 then raise exception 'Found % policies still calling auth.uid() without initplan wrapper',v_bad; end if;
 if exists(select 1 from pg_policies where schemaname='public'
  and policyname='professional_connections_cancel' and cmd<>'UPDATE') then
  raise exception 'Policy command scope changed';
 end if;
 if exists(select 1 from pg_policies where schemaname='public'
  and policyname='business_contact_interactions_manager_insert' and cmd<>'INSERT') then
  raise exception 'Policy command scope changed';
 end if;
end
$verify$;
