export type DocumentParty = { name?: string; nuit?: string; address?: string; email?: string; phone?: string; tax_note?: string };
export type DocumentMetadata = {
  customer?: DocumentParty; issuer?: DocumentParty; description?: string; method?: string; credits?: number;
  period_start?: string; period_end?: string; void_reason?: string; provider_transaction_id?: string;
};

export const paymentMethodLabel = (value: string | null | undefined) =>
  value === "MPESA" ? "M-Pesa" : value === "BANK_TRANSFER" ? "Transferência bancária" : value === "CREDITS" ? "Créditos" : value === "DIRECT" ? "Pagamento directo" : value || "—";

export const documentStatusLabel = (value: string) =>
  ({ DRAFT: "Rascunho", ISSUED: "Por pagar", PAID: "Pago", VOID: "Anulado" } as Record<string, string>)[value] ?? value;

export const documentTypeLabel = (value: string) =>
  ({ INVOICE: "Factura", RECEIPT: "Recibo", CREDIT_PURCHASE: "Compra de créditos", SERVICE_ORDER: "Ordem de serviço", AD_PURCHASE: "Publicidade" } as Record<string, string>)[value] ?? value;

export const metical = (value: number | string | null | undefined, currency = "MZN") => value == null ? "—"
  : `${Number(value).toLocaleString("pt-MZ", { minimumFractionDigits: 2, maximumFractionDigits: 2 })} ${currency}`;

export const maputoDay = (value: string | null | undefined) => value
  ? new Date(value).toLocaleDateString("pt-MZ", { timeZone: "Africa/Maputo", day: "2-digit", month: "2-digit", year: "numeric" })
  : "—";
