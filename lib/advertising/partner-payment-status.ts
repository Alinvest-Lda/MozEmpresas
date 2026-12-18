export type PartnerPaymentStatusInput = {
  status: string;
  paymentMethod: string;
  expiresAt?: string | null;
  now?: number;
};

export function partnerPaymentStatus(input: PartnerPaymentStatusInput): {
  label: string;
  deadlineLabel: string | null;
} {
  const { status, paymentMethod, expiresAt, now = Date.now() } = input;
  const expiry = expiresAt ? new Date(expiresAt).getTime() : NaN;
  const hasValidExpiry = Number.isFinite(expiry);
  const expired = hasValidExpiry && expiry <= now;

  if (status === "PAID") return { label: "Liquidado", deadlineLabel: null };
  if (status === "REFUNDED") return { label: "Estornado", deadlineLabel: null };
  if (status === "CANCELLED") return { label: "Cancelado", deadlineLabel: null };
  if (status === "EXPIRED") return { label: "Expirado", deadlineLabel: null };
  if (status === "FAILED") {
    return {
      label: paymentMethod === "BANK_TRANSFER"
        ? "Prazo bancário expirado · aguarda nova cobrança"
        : "Pagamento falhado",
      deadlineLabel: null,
    };
  }
  if (status === "PENDING" && paymentMethod === "BANK_TRANSFER") {
    return {
      label: expired ? "Prazo bancário expirado · aguarda nova cobrança" : "A aguardar confirmação bancária",
      deadlineLabel: hasValidExpiry && !expired ? expiresAt! : null,
    };
  }
  if (status === "PENDING") return { label: "A aguardar M-Pesa", deadlineLabel: null };
  return { label: "Estado de pagamento não reconhecido (" + status + ")", deadlineLabel: null };
}
