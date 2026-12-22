-- Retire the legacy quote-response RPC. The current requester workflow uses
-- respond_to_service_request(uuid,text), which enforces requester identity,
-- quote validity, state transitions and retry idempotency.
-- The legacy RPC lacks quote-expiry enforcement and permits a broader set of
-- business actors; it must not remain callable as an alternate state path.
revoke all on function public.respond_to_service_request_quote(uuid,text)
  from public, anon, authenticated;
