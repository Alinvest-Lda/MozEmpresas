import { NextResponse, type NextRequest } from "next/server";
import { getPlatformPermissionContext } from "@/lib/auth/platform-permissions";
import { createServiceRoleClient } from "@/lib/supabase/service-role";
import { allRows, csvDate, csvResponse, exportPeriod } from "@/lib/finance/csv";
import { documentStatusLabel, documentTypeLabel, paymentMethodLabel, type DocumentMetadata } from "@/lib/finance/documents";
import { codeLabel } from "@/lib/ui/labels";

export const dynamic = "force-dynamic";

const nameOf = (value: unknown) => (Array.isArray(value) ? value[0] : value as { name?: string } | null)?.name ?? "";

/** Revenue data for the accountant. Identifiers and payer phone numbers are left out. */
export async function GET(request: NextRequest) {
  const { user, supabase, authorized } = await getPlatformPermissionContext("commercial.manage");
  if (!user || !authorized) return NextResponse.json({ error: "FORBIDDEN" }, { status: 403 });
  const query = request.nextUrl.searchParams;
  const type = query.get("tipo") ?? "documentos";
  const period = exportPeriod(query.get("de"), query.get("ate"));
  const back = (reason: string) => NextResponse.redirect(new URL(`/dashboard/admin/monetizacao/documentos?exportacao=${reason}`, request.url));
  if (!period) return back("invalida");
  const client = createServiceRoleClient();
  try {
    if (type === "documentos") {
      const rows = await allRows((first, last) => client.from("financial_documents")
        .select("document_number,document_type,status,amount_mzn,currency,issued_at,metadata,business:business_id(name),partner:partner_account_id(name)")
        .gte("issued_at", period.from).lte("issued_at", period.to).order("issued_at").order("id").range(first, last));
      return csvResponse("documentos", ["Número", "Tipo", "Estado", "Emitido em", "Cliente", "NUIT", "Descrição", "Forma de pagamento", "Valor", "Recebido", "Moeda"], rows.map((row) => {
        const detail = (row.metadata ?? {}) as DocumentMetadata;
        return [row.document_number, documentTypeLabel(row.document_type), documentStatusLabel(row.status), csvDate(row.issued_at), detail.customer?.name || nameOf(row.business) || nameOf(row.partner),
          detail.customer?.nuit, detail.description, detail.method ? paymentMethodLabel(detail.method) : "", Number(row.amount_mzn), row.status === "PAID" && detail.method !== "CREDITS" ? Number(row.amount_mzn) : 0, row.currency];
      }));
    }
    if (type === "pagamentos") {
      const rows = await allRows((first, last) => client.from("financial_payments")
        .select("reference,method,status,amount_mzn,currency,created_at,confirmed_at,provider_transaction_id,business:business_id(name),partner:partner_account_id(name)")
        .gte("created_at", period.from).lte("created_at", period.to).order("created_at").order("id").range(first, last));
      return csvResponse("pagamentos", ["Referência", "Cliente", "Forma de pagamento", "Estado", "Criado em", "Confirmado em", "Transacção", "Valor", "Moeda"], rows.map((row) =>
        [row.reference, nameOf(row.business) || nameOf(row.partner), paymentMethodLabel(row.method), codeLabel(row.status), csvDate(row.created_at), csvDate(row.confirmed_at), row.provider_transaction_id, Number(row.amount_mzn), row.currency]));
    }
    if (type === "recorrentes") {
      const { data, error } = await supabase.rpc("admin_service_subscriptions", { p_limit: 1000 });
      if (error) return back("erro");
      return csvResponse("servicos-recorrentes", ["Empresa", "Serviço", "Estado", "Período", "Início", "Fim", "Renovações", "Valor por período (MZN)"], (data ?? []).map((row: Record<string, string | number | null>) =>
        [row.business_name, row.service_name, codeLabel(String(row.status)), row.renewal_period === "ANNUAL" ? "Anual" : "Mensal", csvDate(row.starts_at as string), csvDate(row.ends_at as string), Number(row.renewals), Number(row.amount_mzn ?? 0)]));
    }
    return back("invalida");
  } catch {
    return back("erro");
  }
}
