export const dynamic = "force-dynamic";

import Link from "next/link";
import { redirect } from "next/navigation";
import styles from "@/components/operations.module.css";
import { getPlatformPermissionContext, hasCurrentPlatformPermission } from "@/lib/auth/platform-permissions";
import { dateLabel, isTrustKind, priceLabel, trustKinds, trustStatuses, type TrustKind } from "@/lib/businesses/trust";

const toHandle = ["UNDER_REVIEW", "IN_PREPARATION", "IN_REVIEW"];
const pageSize = 30;

export default async function TrustReviewPage({ searchParams }: { searchParams?: Promise<{ estado?: string; tipo?: string; pagina?: string }> }) {
  const params = searchParams ? await searchParams : {};
  const { supabase, authorized } = await getPlatformPermissionContext("trust.review");
  if (!authorized) redirect("/dashboard/admin");
  const status = params.estado && (params.estado === "todos" || Object.hasOwn(trustStatuses, params.estado)) ? params.estado : "";
  const kind = params.tipo && isTrustKind(params.tipo) ? params.tipo : "";
  const page = Math.max(1, Math.min(10000, Number.parseInt(params.pagina ?? "1", 10) || 1));
  let query = supabase.from("business_trust_requests").select("id,kind,status,tender_title,tender_entity,tender_deadline,updated_at,businesses(name)", { count: "exact" });
  if (kind) query = query.eq("kind", kind);
  query = status === "todos" ? query : status ? query.eq("status", status) : query.in("status", toHandle);
  const [{ data, count, error }, { data: summary }, canConfigure] = await Promise.all([
    query.order("updated_at", { ascending: status !== "todos" }).range((page - 1) * pageSize, page * pageSize - 1),
    supabase.rpc("admin_business_trust_summary"), hasCurrentPlatformPermission("commercial.manage"),
  ]);
  const rows = (data ?? []) as unknown as { id: string; kind: TrustKind; status: string; tender_title: string | null; tender_entity: string | null; tender_deadline: string | null; updated_at: string; businesses: { name: string } | null }[];
  const pageCount = Math.max(1, Math.ceil((count ?? 0) / pageSize));
  const pageHref = (target: number) => "?" + new URLSearchParams({ ...(status ? { estado: status } : {}), ...(kind ? { tipo: kind } : {}), pagina: String(target) }).toString();

  return <main className="dashboard-main admin-workspace"><div className="dashboard-content">
    <header className="dashboard-topbar"><div className="dashboard-welcome"><span className="dashboard-kicker">Pedidos</span><h1>Verificação e dossiers</h1><p>Analise a documentação das empresas e prepare os dossiers de concurso. A fila mostra primeiro os pedidos parados há mais tempo.</p></div>{canConfigure ? <Link className="btn" href="/dashboard/admin/confianca/definicoes">Definições</Link> : null}</header>
    <div className={styles.cards}>{(summary ?? []).map((item: { kind: TrustKind; to_handle: number; open_requests: number; completed: number; revenue_mzn: number }) => <Link key={item.kind} href={`?tipo=${item.kind}`}><b>{Number(item.to_handle).toLocaleString("pt-MZ")}</b><strong>{trustKinds[item.kind].request}</strong><span>por tratar · {item.open_requests} em curso · {item.completed} concluídos</span><span>Receita: {priceLabel(item.revenue_mzn)}</span></Link>)}</div>
    <section className={styles.panel} aria-label="Fila de pedidos">
      <form className={styles.filters}><label className={styles.hint}>Tipo<br /><select name="tipo" defaultValue={kind}><option value="">Todos</option>{Object.entries(trustKinds).map(([value, item]) => <option key={value} value={value}>{item.request}</option>)}</select></label>
        <label className={styles.hint}>Estado<br /><select name="estado" defaultValue={status}><option value="">Por tratar</option><option value="todos">Todos</option>{Object.entries(trustStatuses).map(([value, item]) => <option key={value} value={value}>{item.label}</option>)}</select></label><button className="btn" type="submit">Filtrar</button></form>
      {error ? <p role="alert">Não foi possível carregar os pedidos. A lista não deve ser entendida como vazia.</p> : rows.length ? <div className={styles.list}>{rows.map((row) => <article className={styles.item} key={row.id}>
        <div className={styles.itemHead}><div><h3><Link href={"/dashboard/admin/confianca/" + row.id}>{row.businesses?.name ?? "Empresa"}</Link></h3><small>{row.tender_title ? `${row.tender_title} · ${row.tender_entity} · prazo ${dateLabel(row.tender_deadline)}` : trustKinds[row.kind].request} · actualizado em {dateLabel(row.updated_at, true)}</small></div><span className={styles.status} data-tone={trustStatuses[row.status]?.tone}>{trustStatuses[row.status]?.label}</span></div>
      </article>)}</div> : <p>Não há pedidos nesta selecção.</p>}
      {pageCount > 1 ? <nav className={styles.pagination} aria-label="Paginação"><span>Página {page} de {pageCount}</span><div>{page > 1 ? <Link className="btn" href={pageHref(page - 1)}>Anterior</Link> : null}{page < pageCount ? <Link className="btn" href={pageHref(page + 1)}>Seguinte</Link> : null}</div></nav> : null}
    </section>
  </div></main>;
}
