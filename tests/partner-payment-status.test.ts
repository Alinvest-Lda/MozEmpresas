import { describe, expect, it } from "vitest";
import { partnerPaymentStatus } from "../lib/advertising/partner-payment-status";

describe("partner payment status presentation", () => {
  const now = Date.parse("2026-12-18T10:00:00.000Z");

  it("distinguishes pending bank transfer before and after its deadline", () => {
    expect(partnerPaymentStatus({ status: "PENDING", paymentMethod: "BANK_TRANSFER", expiresAt: "2026-12-18T11:00:00.000Z", now })).toEqual({
      label: "A aguardar confirmação bancária",
      deadlineLabel: "2026-12-18T11:00:00.000Z",
    });
    expect(partnerPaymentStatus({ status: "PENDING", paymentMethod: "BANK_TRANSFER", expiresAt: "2026-12-18T09:00:00.000Z", now })).toEqual({
      label: "Prazo bancário expirado · aguarda nova cobrança",
      deadlineLabel: null,
    });
  });

  it("does not display invalid dates or misclassify unknown states as refunds", () => {
    expect(partnerPaymentStatus({ status: "PENDING", paymentMethod: "BANK_TRANSFER", expiresAt: "invalid-date", now })).toEqual({
      label: "A aguardar confirmação bancária",
      deadlineLabel: null,
    });
    expect(partnerPaymentStatus({ status: "PROCESSING", paymentMethod: "M-PESA", now }).label).toContain("não reconhecido");
  });

  it("labels terminal payment states explicitly", () => {
    expect(partnerPaymentStatus({ status: "PAID", paymentMethod: "BANK_TRANSFER", now }).label).toBe("Liquidado");
    expect(partnerPaymentStatus({ status: "REFUNDED", paymentMethod: "M-PESA", now }).label).toBe("Estornado");
    expect(partnerPaymentStatus({ status: "CANCELLED", paymentMethod: "BANK_TRANSFER", now }).label).toBe("Cancelado");
    expect(partnerPaymentStatus({ status: "EXPIRED", paymentMethod: "M-PESA", now }).label).toBe("Expirado");
  });
});
