import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const migration = readFileSync("supabase/migrations/20261221210000_b6_mpesa_credit_purchase_end_to_end.sql", "utf8")
  + readFileSync("supabase/migrations/20261231190000_mpesa_align_alinvest_guide_and_sync_settlement.sql", "utf8");
const edge = readFileSync("supabase/functions/mpesa-credit-purchase/index.ts", "utf8");
const callback = readFileSync("supabase/functions/mpesa-c2b-callback/index.ts", "utf8");
const actions = readFileSync("lib/credit-purchases/actions.ts", "utf8");
const form = readFileSync("components/credit-purchase-form.tsx", "utf8");
const page = readFileSync("app/dashboard/monetizacao/creditos/page.tsx", "utf8");

describe("B6.12 M-Pesa credit purchase end-to-end lifecycle", () => {
  it("reserves each C2B initiation exactly once before calling the provider", () => {
    expect(migration).toContain("begin_mpesa_credit_purchase");
    expect(migration).toContain("CREDIT_PURCHASE_BUSINESS_ARCHIVED");
    expect(migration).toContain("for update");
    expect(migration).toContain("mpesa_attempt_state='REQUESTING'");
    expect(edge.indexOf('admin.rpc("begin_mpesa_credit_purchase"')).toBeLessThan(
      edge.indexOf("await providerRequest(cfg, cfg.c2bPath"),
    );
    expect(migration).toContain("to service_role");
  });

  it("requires authenticated user ownership or business-management access", () => {
    expect(edge).toContain("authenticatedUser(req)");
    expect(edge).toContain("canManageBusiness(userId, request.business_id)");
    expect(edge).toContain('.is("archived_at", null)');
    expect(edge).toContain('.in("role", ["owner", "admin", "operator"])');
  });

  it("initiates C2B with the stored request amount, MSISDN, reference and configured shortcode", () => {
    expect(form).toContain('name="mpesa_msisdn"');
    expect(actions).toContain('functions.invoke("mpesa-credit-purchase"');
    expect(edge).toContain("input_CustomerMSISDN: msisdn");
    expect(edge).toContain("input_Amount: Number(reservation.amount_mzn).toFixed(2)");
    expect(edge).toContain("input_ThirdPartyReference: paymentReference");
    expect(edge).toContain("input_TransactionReference: paymentReference");
    expect(edge).toContain("input_ServiceProviderCode: cfg.serviceProviderCode");
  });

  it("retries INS-16 only with the same reference and keeps ambiguous outcomes pending", () => {
    expect(edge).toContain('"UNKNOWN"');
    expect(edge).toContain("attempt <= 3");
    expect(edge).toContain("responseCode !== \"INS-16\"");
    expect(edge).toContain("input_TransactionReference: paymentReference");
    expect(edge).toContain("unknown_outcome_do_not_retry");
    expect(edge).toContain("queryReference");
    expect(edge).toContain("pending_transaction_id_unavailable");
    expect(page).toContain("Consultar estado M-Pesa");
    expect(page).not.toContain("{request.mpesa_gateway_response_desc}");
    expect(edge).not.toContain("response_description: responseDescription");
  });

  it("settles synchronous INS-0 with the exact C2B TransactionID and reconciles uncertain outcomes by query", () => {
    expect(edge).toContain("returnedReference !== request.payment_reference");
    expect(edge).toContain("returnedConversationId !== expectedConversationId");
    expect(edge).toContain('const callbackConversationId = String(callback?.original_conversation_id ?? "");');
    expect(edge).toContain("&& (!request.mpesa_conversation_id || callbackConversationId === request.mpesa_conversation_id);");
    expect(edge).toContain("const expectedConversationId = request.mpesa_conversation_id || (callbackMatchesRequest ? callbackConversationId : \"\")");
    expect(edge).toContain('transactionStatus = String(result.output_ResponseTransactionStatus ?? "N/A")');
    expect(edge).toContain("p_provider_transaction_id: providerTransactionId");
    expect(edge).toContain('if (request.status === "PAID") {');
    expect(migration).toContain("p_response_code='INS-0' and v_status='Completed' and v_tx is not null");
    expect(migration).toContain("public.confirm_mpesa_credit_purchase(");
    expect(migration).toContain("p_provider_transaction_id text");
    expect(migration).toContain("v_result := public.confirm_mpesa_credit_purchase(");
    expect(edge).toContain("finished?.settled === true");
    expect(migration).toContain("UNKNOWN");
    expect(migration).toContain("CREDIT_PURCHASE_REFERENCE_MISMATCH");
    expect(migration).toContain("r.payment_reference=e.third_party_reference");
  });

  it("keeps inbound callback receipt audit-only and routes credit references without settling", () => {
    expect(callback).toContain('.from("credit_purchase_requests")');
    expect(callback).toContain('(creditRequest.mpesa_conversation_id');
    expect(callback).toContain('admin.rpc("record_mpesa_gateway_callback"');
    expect(callback).not.toContain('admin.rpc("confirm_mpesa_credit_purchase"');
    expect(callback).not.toContain('admin.rpc("reconcile_mpesa_credit_purchase"');
  });

  it("keeps all state-changing C2B RPCs service-role-only and callback audit access Super Admin-only", () => {
    expect(migration).toContain("current_setting('request.jwt.claim.role',true),'') <> 'service_role'");
    expect(migration).toContain("revoke all on function public.begin_mpesa_credit_purchase(uuid,text,text) from public,anon,authenticated");
    expect(migration).toContain("revoke all on function public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text) from public,anon,authenticated");
    expect(migration).toContain("revoke all on function public.reconcile_mpesa_credit_purchase(uuid,text,text,text,text,text,timestamptz,jsonb) from public,anon,authenticated");
    expect(migration).toContain("pm.active=true and pm.role='super_admin'");
    expect(migration).toContain("grant execute on function public.admin_list_mpesa_credit_gateway_callbacks(integer) to authenticated");
  });

  it("does not mark rejected initiation as payable and does not settle terminal provider outcomes", () => {
    expect(migration).toContain("p_attempt_state not in ('ACCEPTED','REJECTED','UNKNOWN')");
    expect(migration).toContain("status=case when p_attempt_state='REJECTED' then 'CANCELLED' else status end");
    expect(migration).toContain("v_status in ('Cancelled','Expired')");
    expect(migration).toContain("set status='CANCELLED'");
    expect(migration).toContain("if p_response_code='INS-0' and v_status='Completed' and v_tx is not null");
  });

  it("ties each environment to its own host and keeps the test number restriction in Sandbox", () => {
    expect(edge).toContain('cfg.environment === "production" ? "api.vm.co.mz" : cfg.environment === "sandbox" ? "api.sandbox.vm.co.mz" : ""');
    expect(edge).toContain("!host || baseUrl.hostname !== host");
    expect(edge).toContain("!cfg.production && (!cfg.testMsisdn || msisdn !== cfg.testMsisdn)");
  });

  it("exposes initiation and status actions only for the user's managed business", () => {
    expect(actions).toContain("export async function initiateCreditPurchaseMpesa");
    expect(actions).toContain("export async function reconcileCreditPurchaseMpesa");
    expect(actions).toContain("canManageBusiness(context.supabase, context.user.id, request.business_id)");
  });
});
