export const dynamic = "force-dynamic";

import { getSuperAdminContext } from "@/lib/auth/super-admin";
import { redirect } from "next/navigation";
import { acknowledgeNotificationDeliveryFailure } from "@/lib/notifications/admin-actions";

type Failure = {
  id: string;
  source_module: string;
  source_function: string;
  resource_type: string;
  resource_id: string;
  sqlstate_code: string;
  occurred_at: string;
  acknowledged_at: string | null;
  acknowledgement_note: string | null;
};

function dateLabel(value: string) {
  const date = new Date(value);
  return Number.isNaN(date.getTime())
    ? "Data indisponível"
    : new Intl.DateTimeFormat("pt-MZ", { dateStyle: "medium", timeStyle: "short", timeZone: "Africa/Maputo" }).format(date);
}

export default async function NotificationFailuresPage({ searchParams }: {
  searchParams?: Promise<{ result?: string; estado?: string; page?: string; q?: string }>;
}) {
  const params = await searchParams;
  const { supabase, authorized } = await getSuperAdminContext();
  if (!authorized) redirect("/dashboard/admin");

  const state = params?.estado === "revistas" ? "revistas" : "abertas";
  const search = (params?.q ?? "").trim().slice(0, 120).replace(/[^\p{L}\p{N}\s@.-]/gu, " ").trim();
  const pageSize = 25;
  const requestedPage = Math.max(1, Math.min(10000, Number.parseInt(params?.page ?? "1", 10) || 1));
  const query = () => {
    const base = supabase.from("notification_delivery_failures")
      .select("id,source_module,source_function,resource_type,resource_id,sqlstate_code,occurred_at,acknowledged_at,acknowledgement_note", { count: "exact" })
      .order("occurred_at", { ascending: false });
    const filtered = state === "revistas" ? base.not("acknowledged_at", "is", null) : base.is("acknowledged_at", null);
    return search ? filtered.or(`source_module.ilike.%${search}%,source_function.ilike.%${search}%,resource_type.ilike.%${search}%,resource_id.ilike.%${search}%`) : filtered;
  };
  let currentPage = requestedPage;
  let result = await query().range((currentPage - 1) * pageSize, currentPage * pageSize - 1);
  const total = result.count ?? 0;
  const pageCount = Math.max(1, Math.ceil(total / pageSize));
  if (currentPage > pageCount) {
    currentPage = pageCount;
    result = await query().range((currentPage - 1) * pageSize, currentPage * pageSize - 1);
  }
  const { data, error } = result;
  const failures = (data ?? []) as Failure[];
  const pageHref = (page: number) => "/dashboard/admin/notificacoes-falhadas?" + new URLSearchParams({ ...(state === "revistas" ? { estado: state } : {}), ...(search ? { q: search } : {}), page: String(page) }).toString();

  return <main className="dashboard-main"><div className="dashboard-content">
    <header className="dashboard-topbar">
      <div className="dashboard-welcome"><span className="dashboard-kicker">Sistema</span>
        <h1>Falhas de entrega de notificações</h1>
        <p>Registos técnicos de notificações internas cuja gravação não foi concluída. Não são armazenados conteúdos de mensagens, destinatários ou segredos.</p>
      </div>
    </header>
    {params?.result === "success" ? <p className="notice" role="status">Falha marcada como revista.</p> : null}
    {params?.result === "error" || params?.result === "stale" ? <p className="notice" role="alert">Não foi possível actualizar o registo. Actualize a página e confirme se já foi tratado.</p> : null}
    <nav aria-label="Filtro de falhas" className="commerce-nav">
      <a href={"/dashboard/admin/notificacoes-falhadas" + (search ? "?q=" + encodeURIComponent(search) : "")} aria-current={state === "abertas" ? "page" : undefined}>Por rever</a>
      <a href={"/dashboard/admin/notificacoes-falhadas?estado=revistas" + (search ? "&q=" + encodeURIComponent(search) : "")} aria-current={state === "revistas" ? "page" : undefined}>Revistas</a>
    </nav>
    <section className="dashboard-section"><form method="get" className="filter-bar" role="search">
      {state === "revistas" ? <input type="hidden" name="estado" value="revistas"/> : null}
      <label htmlFor="failure-search">Pesquisar por módulo, operação ou registo
      <input id="failure-search" name="q" type="search" maxLength={120} defaultValue={search} placeholder="Módulo, função, tipo ou ID do registo"/></label>
      <button className="btn" type="submit">Pesquisar</button>
      {search ? <a href={"/dashboard/admin/notificacoes-falhadas" + (state === "revistas" ? "?estado=revistas" : "")} className="btn">Limpar pesquisa</a> : null}
    </form>
    {error ? <div className="notice" role="alert">Não foi possível consultar os registos de falha. A informação não será apresentada como se estivesse vazia.</div>
      : failures.length ? <div className="admin-request-list">
        {failures.map((item) => <article className="admin-request-card admin-failure-card" key={item.id}>
          <div className="admin-request-main">
            <div className="admin-request-meta"><span>{item.source_module}</span><span>{item.resource_type}</span><span>SQLSTATE {item.sqlstate_code}</span></div>
            <h2>{item.source_function}</h2>
            <p>Registo: <code>{item.resource_id}</code></p>
            <small>Ocorrida em {dateLabel(item.occurred_at)}</small>
            {item.acknowledged_at ? <p>Revista em {dateLabel(item.acknowledged_at)}. Nota: {item.acknowledgement_note}</p> : null}
          </div>
          {!item.acknowledged_at ? <form action={acknowledgeNotificationDeliveryFailure} className="commerce-form-grid stacked">
            <input type="hidden" name="failure_id" value={item.id} />
            <label htmlFor={"note-"+item.id}>Registo da análise (8–500 caracteres)</label>
            <textarea id={"note-"+item.id} name="note" minLength={8} maxLength={500} required rows={2} placeholder="Descreva a verificação ou acção tomada" />
            <button className="btn" type="submit">Marcar como revista</button>
          </form> : null}
        </article>)}
      </div> : <div className="admin-request-empty"><strong>Não existem falhas neste filtro.</strong><p>Não há registos para apresentar nesta vista.</p></div>}
    {!error && total > pageSize ? <nav className="pager" aria-label="Paginação das falhas de notificação"><span>Página {currentPage} de {pageCount} · {total.toLocaleString("pt-MZ")} registos</span>{currentPage > 1 ? <a href={pageHref(currentPage - 1)}>Anterior</a> : null}{currentPage < pageCount ? <a href={pageHref(currentPage + 1)}>Seguinte</a> : null}</nav> : null}
    </section>
  </div></main>;
}
