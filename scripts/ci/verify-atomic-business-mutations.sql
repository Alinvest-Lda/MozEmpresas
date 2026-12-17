set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
do $verify$
declare
  v_business_id uuid;
  v_count integer;
begin
  v_business_id := public.create_business_with_owner(
    'Empresa atómica','empresa-atomica',null,null,'Maputo',null,null,null,null,null,true
  );
  if not exists (
    select 1 from public.business_members
    where business_id=v_business_id and user_id=auth.uid() and role='owner'
  ) then raise exception 'owner membership was not created atomically'; end if;

  declare
    v_second_business_id uuid;
    v_second_slug text;
  begin
    v_second_business_id := public.create_business_with_owner(
      'Duplicada','empresa-atomica',null,null,null,null,null,null,null,null,true
    );
    select slug into v_second_slug from public.businesses where id=v_second_business_id;
    if v_second_slug is null or v_second_slug='empresa-atomica' then
      raise exception 'duplicate business slug was not allocated a unique fallback';
    end if;
    if not exists (
      select 1 from public.business_members
      where business_id=v_second_business_id and user_id=auth.uid() and role='owner'
    ) then raise exception 'owner membership missing after collision-safe creation'; end if;
  end;
  select count(*) into v_count from public.businesses;
  if v_count <> 2 then raise exception 'collision-safe creation did not persist exactly two businesses'; end if;

  insert into public.business_portfolio_media(business_id,image_url,title,sort_order)
  values(v_business_id,'https://old.example/image.jpg','Anterior',0);

  begin
    perform public.update_business_with_portfolio(
      v_business_id,'Nome não deve persistir',null,null,'Maputo',null,null,null,null,null,true,
      '[{"url":"https://fail.example","title":"Falha"}]'::jsonb
    );
    raise exception 'fixture media constraint unexpectedly passed';
  exception when check_violation then null;
  end;

  if (select name from public.businesses where id=v_business_id) <> 'Empresa atómica' then
    raise exception 'business update was not rolled back with portfolio failure';
  end if;
  if not exists (select 1 from public.business_portfolio_media where business_id=v_business_id and image_url='https://old.example/image.jpg') then
    raise exception 'previous portfolio was not restored after failed replacement';
  end if;

  if not public.update_business_with_portfolio(
    v_business_id,'Empresa actualizada',null,null,'Matola',null,null,null,null,null,true,
    '[{"url":"https://new.example/image.jpg","title":"Novo"}]'::jsonb
  ) then raise exception 'valid atomic update returned false'; end if;
  if (select name from public.businesses where id=v_business_id) <> 'Empresa actualizada'
     or not exists (select 1 from public.business_portfolio_media where business_id=v_business_id and image_url='https://new.example/image.jpg')
     or exists (select 1 from public.business_portfolio_media where business_id=v_business_id and image_url='https://old.example/image.jpg') then
    raise exception 'successful business/portfolio replacement is inconsistent';
  end if;

  perform set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',false);
  begin
    perform public.update_business_with_portfolio(
      v_business_id,'Unauthorized',null,null,null,null,null,null,null,null,true,'[]'::jsonb
    );
    raise exception 'unauthorized user unexpectedly updated business';
  exception when insufficient_privilege then null;
  end;
end
$verify$;
reset role;
