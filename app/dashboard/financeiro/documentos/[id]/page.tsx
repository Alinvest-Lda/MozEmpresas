export const dynamic = "force-dynamic";

import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { PrintButton } from "@/components/print-button";
import { documentStatusLabel, documentTypeLabel, maputoDay, metical, paymentMethodLabel, type DocumentMetadata, type DocumentParty } from "@/lib/finance/documents";

function Party({ title, party, fallback }: { title: string; party?: DocumentParty; fallback: string }) {
  return <div><span className="dashboard-kicker">{title}</span><strong>{party?.name || fallback}</strong>
    <small>NUIT: {party?.nuit || "não indicado"}</small>
    {party?.address ? <small>{party.address}</small> : null}
    {party?.email ? <small>{party.email}</small> : null}
    {party?.phone ? <small>{party.phone}</small> : null}
  </div>;
}

export default async function FinancialDocumentPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!/^[0-9a-f-]{36}$/i.test(id)) notFound();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  // Row policies return the document only to the company, the partner or the commercial team.
  const { data: document } = await supabase.from("financial_documents")
    .select("id,business_id,document_type,document_number,status,amount_mzn,currency,issued_at,due_at,metadata,businesses:business_id(name)")
    .eq("id", id).maybeSingle();
  if (!document) notFound();
  const detail = (document.metadata ?? {}) as DocumentMetadata;
  const business = Array.isArray(document.businesses) ? document.businesses[0] : document.businesses as { name: string } | null;
  const type = documentTypeLabel(document.document_type);

  return <main className="dashboard-main"><div className="dashboard-content">
    <div className="document-actions"><Link className="btn" href="/dashboard/financeiro">← Gestão financeira</Link><PrintButton /></div>
    <article className="document-sheet" aria-labelledby="document-title">
      <header><div><span className="document-brand">MozEmpresas</span><h1 id="document-title">{type}</h1><p>N.º {document.document_number}</p></div>
        <div><span className="status-pill" data-tone={document.status === "PAID" ? "success" : document.status === "VOID" ? "danger" : "warning"}>{documentStatusLabel(document.status)}</span><p>Emitido em {maputoDay(document.issued_at)}</p></div></header>
      <section className="document-parties"><Party title="Emitido por" party={detail.issuer} fallback="MozEmpresas" /><Party title="Cliente" party={detail.customer} fallback={business?.name ?? "Cliente"} /></section>
      <table><thead><tr><th>Descrição</th><th>Valor</th></tr></thead>
        <tbody><tr><td>{detail.description || type}{detail.period_start && detail.period_end ? <small>Período: {maputoDay(detail.period_start)} a {maputoDay(detail.period_end)}</small> : null}{detail.credits ? <small>Pago com {Number(detail.credits).toLocaleString("pt-MZ")} créditos</small> : null}</td><td>{metical(document.amount_mzn, document.currency)}</td></tr></tbody>
        <tfoot><tr><th>Total</th><td>{metical(document.amount_mzn, document.currency)}</td></tr></tfoot></table>
      <footer>
        {detail.method ? <p>Forma de pagamento: {paymentMethodLabel(detail.method)}{detail.provider_transaction_id ? ` · transacção ${detail.provider_transaction_id}` : ""}</p> : null}
        {document.status === "VOID" ? <p>Documento anulado{detail.void_reason ? `: ${detail.void_reason}` : "."}</p> : null}
        {detail.issuer?.tax_note ? <p>{detail.issuer.tax_note}</p> : null}
      </footer>
    </article>
  </div></main>;
}
