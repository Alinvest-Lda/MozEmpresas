import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const read=(path:string)=>readFileSync(path,"utf8");

describe("B6.2 partner bank transfer proof lifecycle",()=>{
  const migration=read("supabase/migrations/20261218143000_b6_partner_bank_transfer_proof_upload.sql");
  const settlementGuard=read("supabase/migrations/20261221120000_b6_require_partner_bank_transfer_proof.sql");
  const staleProofGuard=read("supabase/migrations/20261221130000_b6_clear_stale_partner_payment_proof.sql");
  const refundReferenceGuard=read("supabase/migrations/20261221140000_b6_guard_partner_refund_reference_collision.sql");
  const refundPaymentGuard=read("supabase/migrations/20261221150000_b6_reconcile_payment_before_partner_refund.sql");
  const uploadRoute=read("app/api/parceiro/publicidade/comprovativo/route.ts");
  const adminRoute=read("app/api/admin/partner-ad-payment-orders/[id]/proof/route.ts");
  const partnerPage=read("app/parceiro/publicidade/page.tsx");
  const partnerComponent=read("components/partner-bank-transfer-proof.tsx");
  const adminPage=read("app/dashboard/admin/publicidade/page.tsx");

  it("stores proof privately and scopes upload to an active partner member and pending bank transfer",()=>{
    expect(migration).toContain("'partner-payment-proofs'");
    expect(migration).toContain("public=false");
    expect(migration).toContain("o.payment_method='BANK_TRANSFER'");
    expect(migration).toContain("o.status='PENDING'");
    expect(migration).toContain("o.proof_path is null");
    expect(migration).toContain("m.active=true");
    expect(migration).toContain("partner_ad_payment_orders_proof_path_unique");
    expect(migration).toContain("references auth.users(id) on delete restrict");
    expect(migration).toContain("proof_size_bytes is not null");
    const singleUploadGuard=read("supabase/migrations/20261221220000_b6_partner_proof_single_upload_guard.sql");
    expect(singleUploadGuard).toContain("pg_advisory_xact_lock");
    expect(singleUploadGuard.indexOf("join public.partner_account_members")).toBeLessThan(singleUploadGuard.indexOf("pg_advisory_xact_lock"));
    expect(singleUploadGuard).toContain("partner-payment-proof:");
    expect(singleUploadGuard).toContain("storage.objects so");
    expect(singleUploadGuard).toContain("grant execute on function public.can_upload_partner_payment_proof(text) to authenticated");
    expect(singleUploadGuard).toContain("and public.can_upload_partner_payment_proof((storage.foldername(name))[2])");
  });

  it("validates identity, ownership, size, MIME and file signature before storage",()=>{
    expect(uploadRoute).toContain("supabase.auth.getUser()");
    expect(uploadRoute).toContain("request.headers.get(\"origin\")");
    expect(uploadRoute).toContain("contentLength > MAX_BYTES + 256 * 1024");
    expect(uploadRoute).toContain('file.size > MAX_BYTES');
    expect(uploadRoute).toContain("TYPES[file.type");
    expect(uploadRoute).toContain("type.signature(bytes)");
    expect(uploadRoute).toContain('order.payment_method !== "BANK_TRANSFER"');
    expect(uploadRoute).toContain('order.status !== "PENDING"');
    expect(uploadRoute).toContain("order.proof_path");
    expect(uploadRoute).toContain('.is("proof_path", null)');
    expect(uploadRoute).toContain('await admin.storage.from("partner-payment-proofs").remove([path])');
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

  it("does not settle or activate a campaign when proof is submitted",()=>{
    expect(uploadRoute).toContain("proof_submitted_at");
    expect(uploadRoute).not.toContain("status: \"PAID\"");
    expect(uploadRoute).not.toContain("status: \"CONFIRMED\"");
    expect(uploadRoute).not.toContain("partner_ad_campaigns");
    expect(partnerComponent).toContain("O pagamento permanece pendente");
    expect(partnerComponent).toContain("O envio não confirma nem activa a campanha");
  });

  it("lets the partner submit one proof and shows the admin a protected review link",()=>{
    expect(partnerPage).toContain("PartnerBankTransferProof");
    expect(partnerPage).toContain("proof_submitted_at");
    expect(adminPage).toContain("proof_path");
    expect(adminPage).toContain("/api/admin/partner-ad-payment-orders/");
    expect(adminPage).toContain("Abrir comprovativo (acesso protegido)");
    expect(adminRoute).toContain("getSuperAdminContext()");
    expect(adminRoute).toContain("createSignedUrl(order.proof_path,TTL,{download:true})");
    expect(adminRoute).toContain('status:303');
  });
});
