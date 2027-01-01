import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { secondFactorState } from "@/lib/auth/second-factor";
import { getManagedBusinessIds } from "@/lib/businesses/permissions";
import { allRows, csvDate, csvResponse, exportPeriod } from "@/lib/finance/csv";
import { documentStatusLabel, documentTypeLabel, paymentMethodLabel, type DocumentMetadata } from "@/lib/finance/documents";

export const dynamic = "force-dynamic";

/** Documents of the companies the user manages, for their accountant. */
export async function GET(request: NextRequest) {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user || await secondFactorState(supabase, user) === "PENDING") return NextResponse.redirect(new URL("/login?next=/dashboard/financeiro", request.url));
  const period = exportPeriod(request.nextUrl.searchParams.get("de"), request.nextUrl.searchParams.get("ate"));
  const businesses = await getManagedBusinessIds(supabase, user.id);
  if (!period || !businesses.length) return NextResponse.redirect(new URL("/dashboard/financeiro?exportacao=invalida", request.url));
  try {
    const rows = await allRows((first, last) => supabase.from("financial_documents")
      .select("document_number,document_type,status,amount_mzn,currency,issued_at,metadata")
      .in("business_id", businesses).gte("issued_at", period.from).lte("issued_at", period.to)
      .order("issued_at").order("id").range(first, last));
    return csvResponse("documentos", ["Número", "Tipo", "Estado", "Emitido em", "Empresa", "NUIT", "Descrição", "Forma de pagamento", "Valor", "Moeda"], rows.map((row) => {
      const detail = (row.metadata ?? {}) as DocumentMetadata;
      return [row.document_number, documentTypeLabel(row.document_type), documentStatusLabel(row.status), csvDate(row.issued_at), detail.customer?.name,
        detail.customer?.nuit, detail.description, detail.method ? paymentMethodLabel(detail.method) : "", Number(row.amount_mzn), row.currency];
    }));
  } catch {
    return NextResponse.redirect(new URL("/dashboard/financeiro?exportacao=erro", request.url));
  }
}
