export const dynamic = "force-dynamic";

import Link from "next/link";
import { redirect } from "next/navigation";
import { getPlatformPermissionContext, getCurrentPlatformRole } from "@/lib/auth/platform-permissions";
import { savePlatformBilling } from "@/lib/finance/actions";
import { documentStatusLabel, documentTypeLabel, maputoDay, metical, type DocumentMetadata } from "@/lib/finance/documents";

const PAGE = 30;
const messages: Record<string, string> = {
  guardados: "Dados guardados. Valem para os próximos documentos e compras.",
  invalidos: "Indique o nome legal, um NUIT com 9 algarismos e uma taxa entre 0 e 30%.",
  erro: "Não foi possível guardar. Tente novamente.",
};

export default async function IssuedDocumentsPage({ searchParams }: { searchParams: Promise<{ pagina?: string; numero?: string; dados?: string; exportacao?: string }> }) {
  const params = await searchParams;
  const page = Math.max(1, Math.min(10000, Number.parseInt(params.pagina ?? "1", 10) || 1));
  const number = (params.numero ?? "").trim().slice(0, 60);
  const { supabase, user, authorized } = await getPlatformPermissionContext("commercial.manage");
  if (!user) redirect("/login?next=/dashboard/admin/monetizacao/documentos");
  if (!authorized) redirect("/dashboard/admin");
  let query = supabase.from("financial_documents").select("id,document_number,document_type,status,amount_mzn,currency,issued_at,metadata", { count: "exact" }).order("issued_at", { ascending: false });
  if (number) query = query.ilike("document_number", `%${number.replace(/[%_\\]/g, "\\$&")}%`);
  const [{ data: documents, count, error }, { data: issuer }, role] = await Promise.all([
    query.range((page - 1) * PAGE, page * PAGE - 1),
    supabase.from("platform_billing_settings").select("legal_name,nuit,address,email,phone,tax_note,price_surcharge_percent").maybeSingle(),
    getCurrentPlatformRole(),
  ]);
  const pages = Math.max(1, Math.ceil((count ?? 0) / PAGE));
  const href = (target: number) => `/dashboard/admin/monetizacao/documentos?pagina=${target}${number ? `&numero=${encodeURIComponent(number)}` : ""}`;

  return <main className="dashboard-main admin-workspace"><div className="dashboard-content">
    <header className="dashboard-topbar"><div><span className="dashboard-kicker">Comércio · Facturação</span><h1>Facturas e exportação</h1><p>Documentos emitidos a empresas e parceiros, dados que neles constam e ficheiros para a contabilidade.</p></div><div className="page-summary"><strong>{error ? "—" : (count ?? 0).toLocaleString("pt-MZ")}</strong><span>documentos</span></div></header>
    {params.dados && messages[params.dados] ? <div className="notice" role={params.dados === "guardados" ? "status" : "alert"}>{messages[params.dados]}</div> : null}
    {params.exportacao ? <div className="notice" role="alert">{params.exportacao === "invalida" ? "Período de exportação inválido." : "Não foi possível exportar. Escolha um período mais curto e tente novamente."}</div> : null}
    <section className="dashboard-section"><div className="dashboard-section-head"><div><span className="dashboard-kicker">Contabilidade</span><h2>Exportar para Excel</h2><p>Sem datas, exporta desde o início do ano até hoje. Para apurar a receita use a coluna “Recebido”: uma compra com créditos já conta quando os créditos foram pagos.</p></div></div>
      <form className="filter-bar inset" method="get" action="/dashboard/admin/monetizacao/exportar">
        <label><span>Conteúdo</span><select name="tipo" defaultValue="documentos"><option value="documentos">Documentos emitidos</option><option value="pagamentos">Pagamentos</option></select></label>
        <label><span>De</span><input type="date" name="de" /></label><label><span>Até</span><input type="date" name="ate" /></label>
        <div className="filter-actions"><button className="btn primary" type="submit">Exportar CSV</button></div>
      </form></section>
    {!issuer ? <div className="notice" role="status">Os documentos ainda saem sem o nome legal e o NUIT da ALINVEST. {role === "super_admin" ? "Preencha os dados abaixo." : "Peça a um Super Admin para os preencher."}</div> : null}
    {role === "super_admin" ? <section className="dashboard-section"><div className="dashboard-section-head"><div><span className="dashboard-kicker">Emissor</span><h2>Dados das facturas e taxa nos preços</h2><p>A taxa soma-se aos preços pagos em dinheiro: serviços, pacotes de créditos e publicidade. O cliente vê e paga o preço final. Compras com créditos não a pagam outra vez e os valores acordados com parceiros não mudam. Documentos e pedidos já criados ficam como estão.</p></div></div>
      <form action={savePlatformBilling} className="commerce-form-grid">
        <label><span>Nome legal</span><input name="legal_name" required minLength={2} maxLength={200} defaultValue={issuer?.legal_name ?? ""} /></label>
        <label><span>NUIT</span><input name="nuit" required inputMode="numeric" pattern="[0-9 ]{9,11}" defaultValue={issuer?.nuit ?? ""} /></label>
        <label><span>Morada</span><input name="address" maxLength={300} defaultValue={issuer?.address ?? ""} /></label>
        <label><span>Email</span><input name="email" type="email" maxLength={200} defaultValue={issuer?.email ?? ""} /></label>
        <label><span>Telefone</span><input name="phone" maxLength={40} defaultValue={issuer?.phone ?? ""} /></label>
        <label><span>Nota fiscal na factura</span><textarea name="tax_note" maxLength={500} rows={2} defaultValue={issuer ? issuer.tax_note ?? "" : "Regime ISPC. Não há cobrança de IVA."} /></label>
        <label><span>Taxa acrescida aos preços (%)</span><input name="price_surcharge_percent" inputMode="decimal" pattern="[0-9]{1,2}([.,][0-9]{1,2})?" title="Entre 0 e 30, com até duas casas decimais" defaultValue={String(issuer?.price_surcharge_percent ?? 0).replace(".", ",")} /></label>
        <div><button className="btn primary" type="submit">Guardar dados</button></div>
      </form></section> : null}
    <section className="dashboard-section"><div className="dashboard-section-head"><div><span className="dashboard-kicker">Arquivo</span><h2>Documentos emitidos</h2></div></div>
      <form className="filter-bar inset" method="get"><label><span>Número do documento</span><input name="numero" defaultValue={number} maxLength={60} /></label><div className="filter-actions"><button className="btn primary" type="submit">Pesquisar</button>{number ? <Link className="btn" href="/dashboard/admin/monetizacao/documentos">Limpar</Link> : null}</div></form>
      {error ? <div className="notice" role="alert">Não foi possível carregar os documentos.</div> : documents?.length ? documents.map((document) => { const detail = (document.metadata ?? {}) as DocumentMetadata; return <article className="record" key={document.id}><div className="record-head"><div><strong>{document.document_number}</strong><small>{detail.customer?.name || "Cliente"} · {detail.description || documentTypeLabel(document.document_type)} · {maputoDay(document.issued_at)}</small></div><span className="status-pill" data-tone={document.status === "PAID" ? "success" : document.status === "VOID" ? "danger" : "warning"}>{documentStatusLabel(document.status)}</span></div><div className="record-links"><strong>{metical(document.amount_mzn, document.currency)}</strong><Link href={`/dashboard/financeiro/documentos/${document.id}`}>Abrir documento</Link></div></article>; }) : <p className="muted">{number ? "Nenhum documento com este número." : "Ainda não foram emitidos documentos."}</p>}
      {pages > 1 ? <nav className="document-actions" aria-label="Paginação"><span className="muted">Página {page} de {pages}</span><div>{page > 1 ? <Link className="btn" href={href(page - 1)}>Anterior</Link> : null} {page < pages ? <Link className="btn" href={href(page + 1)}>Seguinte</Link> : null}</div></nav> : null}
    </section>
  </div></main>;
}
