-- Preserve append-only adjustment events by creating the ledger row first
-- and linking it in the initial INSERT. No post-insert UPDATE is permitted.
create or replace function public.admin_adjust_credit_wallet(
  p_wallet_id uuid,
  p_delta_credits integer,
  p_reason text,
  p_idempotency_key uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_wallet public.business_credit_wallets;
  v_existing public.credit_wallet_adjustment_events;
  v_event_id uuid;
  v_transaction_id uuid;
  v_before integer;
  v_after integer;
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if v_actor is null or not exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  ) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;

  if p_wallet_id is null or p_idempotency_key is null or p_delta_credits is null
     or p_delta_credits = 0 or abs(p_delta_credits::bigint) > 1000000
     or v_reason is null or length(v_reason) < 10 or length(v_reason) > 500 then
    raise exception 'INVALID_ADJUSTMENT' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(p_idempotency_key::text, 0));

  select * into v_existing
  from public.credit_wallet_adjustment_events
  where idempotency_key = p_idempotency_key;
  if found then
    if v_existing.wallet_id <> p_wallet_id
       or v_existing.delta_credits <> p_delta_credits
       or v_existing.reason <> v_reason then
      raise exception 'IDEMPOTENCY_KEY_CONFLICT' using errcode = '23505';
    end if;
    return jsonb_build_object(
      'adjustment_id', v_existing.id,
      'balance_after', v_existing.balance_after,
      'already_processed', true
    );
  end if;

  select * into v_wallet
  from public.business_credit_wallets
  where id = p_wallet_id
  for update;
  if not found then
    raise exception 'WALLET_NOT_FOUND' using errcode = 'P0002';
  end if;

  v_before := v_wallet.balance_credits;
  v_after := v_before + p_delta_credits;
  if v_after < 0 then
    raise exception 'INSUFFICIENT_CREDIT_BALANCE' using errcode = '23514';
  end if;

  v_event_id := gen_random_uuid();

  -- The ledger points to the pre-generated immutable event identifier.
  insert into public.credit_transactions (
    wallet_id, type, credits, amount_mzn, reference_type, reference_id, description
  ) values (
    v_wallet.id, 'ADJUSTMENT', p_delta_credits, null,
    'CREDIT_WALLET_ADJUSTMENT', v_event_id,
    'Ajuste administrativo: ' || v_reason
  ) returning id into v_transaction_id;

  -- The event and its ledger link are persisted atomically on first insert.
  insert into public.credit_wallet_adjustment_events (
    id, idempotency_key, wallet_id, business_id, actor_user_id, delta_credits,
    reason, balance_before, balance_after, transaction_id
  ) values (
    v_event_id, p_idempotency_key, v_wallet.id, v_wallet.business_id, v_actor,
    p_delta_credits, v_reason, v_before, v_after, v_transaction_id
  );

  update public.business_credit_wallets
  set balance_credits = v_after, updated_at = now()
  where id = v_wallet.id;

  return jsonb_build_object(
    'adjustment_id', v_event_id,
    'balance_after', v_after,
    'already_processed', false
  );
end;
$function$;
