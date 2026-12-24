import { existsSync, readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const read=(path:string)=>readFileSync(path,"utf8");

describe("B6.2 partner bank transfer proof lifecycle",()=>{
  const migration=read("supabase/migrations/20261221105000_b6_partner_bank_transfer_proof_upload.sql");
  const settlementGuard=read("supabase/migrations/20261221120000_b6_require_partner_bank_transfer_proof.sql");
  const staleProofGuard=read("supabase/migrations/20261221130000_b6_clear_stale_partner_payment_proof.sql");
  const refundReferenceGuard=read("supabase/migrations/20261221140000_b6_guard_partner_refund_reference_collision.sql");
  const refundPaymentGuard=read("supabase/migrations/20261221150000_b6_reconcile_payment_before_partner_refund.sql");
  const adminRoute=read("app/api/admin/partner-ad-payment-orders/[id]/proof/route.ts");
  const adminPage=read("app/dashboard/admin/publicidade/page.tsx");
  const retirement=read("supabase/migrations/20261224081000_retire_partner_payment_proof_upload.sql");

  it("preserves historical private proof records but removes external upload and read access",()=>{
    expect(migration).toContain("'partner-payment-proofs'");
    expect(migration).toContain("public=false");
    expect(migration).toContain("partner_ad_payment_orders_proof_path_unique");
    expect(migration).toContain("proof_size_bytes is not null");
    expect(retirement).toContain('drop policy if exists "partner campaign proof upload"');
    expect(retirement).toContain('drop policy if exists "partner campaign proof read"');
    expect(retirement).toContain("drop function if exists public.can_upload_partner_payment_proof(text)");
    expect(retirement).toContain('partner ad payment order superadmin read');
    expect(existsSync("app/api/parceiro/publicidade/comprovativo/route.ts")).toBe(false);
    expect(existsSync("app/parceiro/publicidade/page.tsx")).toBe(false);
    expect(existsSync("components/partner-bank-transfer-proof.tsx")).toBe(false);
  });

  it("requires an existing private proof object before an admin can confirm bank transfer settlement",()=>{
    expect(settlementGuard).toContain("admin_confirm_partner_bank_transfer(uuid,text)");
    expect(settlementGuard).toContain("v_order.proof_path is null");
    expect(settlementGuard).toContain("so.bucket_id='partner-payment-proofs'");
    expect(settlementGuard).toContain("so.name=v_order.proof_path");
    expect(settlementGuard).toContain("BANK_TRANSFER_PROOF_REQUIRED");
    expect(settlementGuard).toContain("B6.3_BANK_TRANSFER_PROOF_GUARD_ANCHOR_MISMATCH");
    expect(settlementGuard).toContain("grant execute on function public.admin_confirm_partner_bank_transfer(uuid,text) to authenticated");
  });

  it("clears evidence from a failed payment attempt when a campaign payment is reissued",()=>{
    expect(staleProofGuard).toContain("admin_issue_partner_ad_payment(uuid,text,numeric)");
    expect(staleProofGuard).toContain("proof_path=null");
    expect(staleProofGuard).toContain("proof_submitted_at=null");
    expect(staleProofGuard).toContain("proof_submitted_by=null");
    expect(staleProofGuard).toContain("proof_mime_type=null");
    expect(staleProofGuard).toContain("proof_size_bytes=null");
    expect(staleProofGuard).toContain("B6.4_STALE_PROOF_RESET_ANCHOR_MISMATCH");
  });

  it("prevents partner refund references from colliding with financial payment references",()=>{
    expect(refundReferenceGuard).toContain("admin_cancel_partner_ad_campaign(uuid,text,text)");
    expect(refundReferenceGuard).toContain("fp.reference=v_reference");
    expect(refundReferenceGuard).toContain("fp.provider_transaction_id=v_reference");
    expect(refundReferenceGuard).toContain("B6.5_REFUND_REFERENCE_GUARD_ANCHOR_MISMATCH");
    expect(refundReferenceGuard).toContain("grant execute on function public.admin_cancel_partner_ad_campaign(uuid,text,text) to authenticated");
  });

  it("reconciles the underlying confirmed payment before recording a partner refund",()=>{
    expect(refundPaymentGuard).toContain("admin_cancel_partner_ad_campaign(uuid,text,text)");
    expect(refundPaymentGuard).toContain("v_payment.status<>'CONFIRMED'");
    expect(refundPaymentGuard).toContain("v_payment.method is distinct from v_order.payment_method");
    expect(refundPaymentGuard).toContain("v_payment.partner_account_id is distinct from v_order.account_id");
    expect(refundPaymentGuard).toContain("v_payment.amount_mzn is distinct from v_order.amount_mzn");
    expect(refundPaymentGuard).toContain("CAMPAIGN_PAYMENT_NOT_CONFIRMED");
    expect(refundPaymentGuard).toContain("B6.6_PARTNER_REFUND_PAYMENT_GUARD_ANCHOR_MISMATCH");
  });


  it("enforces one partner campaign credit-refund ledger entry per campaign",()=>{
    const ledgerGuard=read("supabase/migrations/20261221160000_b6_partner_refund_ledger_idempotency.sql");
    expect(ledgerGuard).toContain("credit_transactions_partner_campaign_refund_once_uidx");
    expect(ledgerGuard).toContain("reference_type='PARTNER_AD_CAMPAIGN'");
    expect(ledgerGuard).toContain("type='REFUND'");
    expect(ledgerGuard).toContain("B6.7_DUPLICATE_PARTNER_CAMPAIGN_REFUND_LEDGER_ROWS");
    expect(ledgerGuard).toContain("create unique index if not exists");
  });


  it("requires source consumption reconciliation before credit refunds",()=>{
    const refundGuard=read("supabase/migrations/20261221170000_b6_credit_refund_source_reconciliation.sql");
    expect(refundGuard).toContain("guard_credit_refund_source");
    expect(refundGuard).toContain("CREDIT_REFUND_SOURCE_NOT_FOUND_OR_MISMATCH");
    expect(refundGuard).toContain("for key share");
    expect(refundGuard).toContain("v_source.wallet_id is distinct from new.wallet_id");
    expect(refundGuard).toContain("-v_source.credits <> new.credits");
    expect(refundGuard).toContain("credit_transactions_platform_service_refund_once_uidx");
    expect(refundGuard).toContain("credit_transactions_business_promotion_refund_once_uidx");
  });


  it("keeps the credit transaction ledger append-only",()=>{
    const appendOnly=read("supabase/migrations/20261221180000_b6_credit_ledger_append_only.sql");
    expect(appendOnly).toContain("CREDIT_LEDGER_IMMUTABLE");
    expect(appendOnly).toContain("before update or delete on public.credit_transactions");
    expect(appendOnly).toContain("revoke update, delete, truncate on table public.credit_transactions from service_role");
  });


  it("restricts direct service-role wallet mutations to audited RPCs",()=>{
    const walletGuard=read("supabase/migrations/20261221190000_b6_wallet_balance_rpc_only.sql");
    expect(walletGuard).toContain("revoke insert, update, delete, truncate on table public.business_credit_wallets from service_role");
  });

  it("keeps historical proof review available only to authorised Super Admins",()=>{
    expect(adminPage).toContain("proof_path");
    expect(adminPage).toContain("/api/admin/partner-ad-payment-orders/");
    expect(adminPage).toContain("Abrir comprovativo (acesso protegido)");
    expect(adminRoute).toContain("getSuperAdminContext()");
    expect(adminRoute).toContain("createSignedUrl(order.proof_path,TTL,{download:true})");
    expect(adminRoute).toContain('status:303');
  });
});
