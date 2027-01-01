export const dynamic = "force-dynamic";

import Link from "next/link";
import { redirect } from "next/navigation";
import { getPlatformPermissionContext } from "@/lib/auth/platform-permissions";
import { maputoDay, metical } from "@/lib/finance/documents";

type Row = { subscription_id: string; business_name: string; service_name: string; status: string; starts_at: string; ends_at: string; renewal_period: string; amount_mzn: number | null; renewals: number };
const DAY = 86_400_000;
const views = { activos: "Activos", terminar: "Terminam em 30 dias", terminados: "Terminados" } as const;

export default async function RecurringServicesPage({ searchParams }: { searchParams: Promise<{ ver?: string }> }) {
  const params = await searchParams;
  const view = params.ver && params.ver in views ? params.ver as keyof typeof views : "activos";
  const { supabase, user, authorized } = await getPlatformPermissionContext("commercial.manage");
  if (!user) redirect("/login?next=/dashboard/admin/monetizacao/recorrentes");
  if (!authorized) redirect("/dashboard/admin");
  const { data, error } = await supabase.rpc("admin_service_subscriptions", { p_limit: 1000 });
  const rows = (data ?? []) as Row[];
  const now = new Date().getTime();
  const active = rows.filter((row) => row.status === "ACTIVE");
  const ending = active.filter((row) => new Date(row.ends_at).getTime() - now <= 30 * DAY);
  const ended = rows.filter((row) => row.status === "EXPIRED");
  const monthly = active.reduce((sum, row) => sum + Number(row.amount_mzn ?? 0) / (row.renewal_period === "ANNUAL" ? 12 : 1), 0);
  const shown = view === "terminar" ? ending : view === "terminados" ? ended : active;

  return <main className="dashboard-main admin-workspace"><div className="dashboard-content">
    <header className="dashboard-topbar"><div><span className="dashboard-kicker">Comércio · Receita recorrente</span><h1>Serviços recorrentes</h1><p>Empresas com serviços mensais ou anuais, quando terminam e quem ainda não renovou. Os clientes são avisados 7 dias e 1 dia antes do fim.</p></div>
      <a className="btn" href="/dashboard/admin/monetizacao/exportar?tipo=recorrentes">Exportar CSV</a></header>
    {error ? <div className="notice" role="alert">Não foi possível carregar os serviços recorrentes. Actualize a página.</div> : <>
      <section className="metric-cards" aria-label="Indicadores de receita recorrente">
        <article><span>Receita mensal contratada</span><strong>{metical(monthly)}</strong><small>Serviços anuais contam um doze avos</small></article>
        <article><span>Serviços activos</span><strong>{active.length}</strong><small>Dentro do período pago</small></article>
        <article><span>Terminam em 30 dias</span><strong>{ending.length}</strong><small>Por renovar</small></article>
        <article><span>Terminados sem renovação</span><strong>{ended.length}</strong><small>Clientes a recuperar</small></article>
      </section>
      <section className="dashboard-section">
        <nav className="commerce-nav" aria-label="Filtrar serviços recorrentes">{Object.entries(views).map(([key, label]) => <Link key={key} href={`/dashboard/admin/monetizacao/recorrentes?ver=${key}`} aria-current={view === key ? "page" : undefined}>{label}</Link>)}</nav>
        {shown.length ? shown.map((row) => <article className="record" key={row.subscription_id}><div className="record-head"><div><strong>{row.business_name}</strong><small>{row.service_name} · {row.renewal_period === "ANNUAL" ? "Anual" : "Mensal"} · {Number(row.renewals) ? `${row.renewals} renovação(ões)` : "sem renovações"}</small></div><span className="status-pill" data-tone={row.status !== "ACTIVE" ? "danger" : new Date(row.ends_at).getTime() - now <= 7 * DAY ? "warning" : "success"}>{row.status === "ACTIVE" ? "Até" : "Terminou em"} {maputoDay(row.ends_at)}</span></div><p>{metical(row.amount_mzn)} por {row.renewal_period === "ANNUAL" ? "ano" : "mês"}</p></article>) : <p className="muted">Nenhum serviço nesta lista.</p>}
      </section>
    </>}
  </div></main>;
}
