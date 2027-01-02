import { codeLabel } from "@/lib/ui/labels";
export const dynamic = "force-dynamic";

import { redirect } from "next/navigation";
import { getSuperAdminContext } from "@/lib/auth/super-admin";
import { isEmailConfigured } from "@/lib/email/resend";
import { activateNotificationEmails, retryNotificationEmails } from "@/lib/notifications/actions";
import { createAdminClient } from "@/lib/security/rate-limit";

const WINDOW_DAYS = 30;
const SAMPLE_LIMIT = 3000;

function number(value: number | null) {
  return new Intl.NumberFormat("pt-MZ").format(value ?? 0);
}

function dateLabel(value: string) {
  return new Date(value).toLocaleDateString("pt-MZ", { timeZone: "Africa/Maputo", day: "2-digit", month: "short" });
}

const emailMessages: Record<string, string> = {
  activo: "Entrega automática activada. A base de dados inicia o envio de cinco em cinco minutos.",
  configurar: "Faltam dados no alojamento: SMTP_USER e SMTP_PASSWORD (ou RESEND_API_KEY e RESEND_FROM_EMAIL) e CRON_SECRET (mínimo 24 caracteres).",
  repetir: "As mensagens falhadas voltaram à fila.",
  erro: "Não foi possível concluir a operação. Tente novamente.",
};

export default async function AdminNotificationsPage({ searchParams }: { searchParams: Promise<{ emails?: string }> }) {
  const { emails: emailResult } = await searchParams;
  const { supabase, authorized } = await getSuperAdminContext();
  if (!authorized) redirect("/dashboard/admin");

  const client = createAdminClient();
  if (!client) {
    return <main className="dashboard-main admin-workspace"><div className="dashboard-content"><section className="dashboard-section"><h1>Notificações</h1><div className="notice" role="alert">Os indicadores de notificações estão indisponíveis: o acesso de métricas administrativas não está configurado.</div></section></div></main>;
  }

  const since = new Date(Date.now() - WINDOW_DAYS * 24 * 60 * 60 * 1000).toISOString();
  const [
    { count: totalRecent, error: recentError },
    { count: unreadTotal, error: unreadError },
    { data: sample, count: sampleCount, error: sampleError },
  ] = await Promise.all([
    client.from("notifications").select("id", { count: "exact", head: true }).gte("created_at", since),
    client.from("notifications").select("id", { count: "exact", head: true }).is("read_at", null),
    client.from("notifications").select("type,created_at,read_at", { count: "exact" }).gte("created_at", since).order("created_at", { ascending: false }).limit(SAMPLE_LIMIT),
  ]);

  const { data: emailSummary } = await supabase.rpc("admin_notification_email_summary");
  const emails = emailSummary as { pending: number; sent: number; failed: number; last_sent_at: string | null; scheduled: boolean } | null;
  const providerReady = isEmailConfigured();

  const errors = [recentError, unreadError, sampleError].some(Boolean);
  const typeCounts = new Map<string, { total: number; unread: number }>();
  const daily = new Map<string, number>();
  for (const row of sample ?? []) {
    const type = row.type || "Sem tipo";
    const stats = typeCounts.get(type) ?? { total: 0, unread: 0 };
    stats.total += 1;
    if (!row.read_at) stats.unread += 1;
    typeCounts.set(type, stats);
    const key = dateLabel(row.created_at);
    daily.set(key, (daily.get(key) ?? 0) + 1);
  }
  const typeRows = [...typeCounts.entries()].sort((a, b) => b[1].total - a[1].total);
  const dayRows = [...daily.entries()];

  return <main className="dashboard-main admin-workspace"><div className="dashboard-content">
    <header className="dashboard-topbar"><div className="dashboard-welcome"><span className="dashboard-kicker">Sistema</span><h1>Notificações</h1><p>Visão agregada do volume, pendências de leitura e tipos de notificação. Esta página não expõe destinatários nem conteúdo individual.</p></div><a className="btn" href="/dashboard/admin">Voltar ao painel</a></header>
    <section className="dashboard-section">
      {errors ? <div className="notice" role="alert">Uma ou mais consultas falharam. Os totais são ocultados e não devem ser interpretados como zero.</div> : null}
      <div className="metric-cards">
        <article><span>Criadas · 30 dias</span><strong>{errors ? "—" : number(totalRecent)}</strong><span>Volume total no período</span></article>
        <article><span>Por ler · global</span><strong>{errors ? "—" : number(unreadTotal)}</strong><span>Notificações ainda não lidas</span></article>
        <article><span>Tipos activos</span><strong>{errors ? "—" : typeRows.length}</strong><span>Tipos observados na amostra de 30 dias</span></article>
      </div>
      {sampleCount !== null && sampleCount > SAMPLE_LIMIT ? <div className="notice">A classificação por tipo e tendência diária baseiam-se numa amostra limitada a {number(SAMPLE_LIMIT)} registos dos {number(sampleCount)} existentes. Os totais acima são consultas exactas.</div> : null}
    </section>
    <section className="dashboard-section">
      <div className="dashboard-section-head"><div><span className="dashboard-kicker">Distribuição</span><h2>Volume por tipo</h2><p>Contagens da amostra de notificações dos últimos 30 dias.</p></div></div>
      {errors ? <div className="notice" role="alert">Distribuição indisponível devido a erro de consulta.</div> : typeRows.length ? <div className="value-list">{typeRows.map(([type,stats])=><div key={type}><strong>{codeLabel(type)}</strong><span>{number(stats.unread)} por ler · {number(stats.total-stats.unread)} lidas</span><b>{number(stats.total)}</b></div>)}</div> : <div className="admin-request-empty"><strong>Sem notificações no período.</strong></div>}
    </section>
    <section className="dashboard-section">
      <div className="dashboard-section-head"><div><span className="dashboard-kicker">Tendência</span><h2>Volume diário</h2><p>Registos agrupados por dia (amostra de 30 dias).</p></div></div>
      {errors ? <div className="notice">Tendência indisponível.</div> : dayRows.length ? <div className="value-list">{dayRows.map(([day,count])=><div key={day}><strong>{day}</strong><b>{number(count)}</b></div>)}</div> : <div className="admin-request-empty"><strong>Sem actividade no período.</strong></div>}
    </section>
    <section className="dashboard-section">
      <div className="dashboard-section-head"><div><span className="dashboard-kicker">Email</span><h2>Entrega por email</h2><p>Os avisos importantes seguem também por email a quem não os desligou. Falhas são repetidas até cinco vezes.</p></div>
        <span className="status-pill" data-tone={providerReady && emails?.scheduled ? "success" : "warning"}>{!providerReady ? "Serviço de email por configurar" : emails?.scheduled ? "Entrega automática activa" : "Por activar"}</span></div>
      {emailResult && emailMessages[emailResult] ? <div className="notice" role={["activo", "repetir"].includes(emailResult) ? "status" : "alert"}>{emailMessages[emailResult]}</div> : null}
      {emails ? <div className="metric-cards"><article><span>Na fila</span><strong>{number(emails.pending)}</strong></article><article><span>Enviados · 30 dias</span><strong>{number(emails.sent)}</strong></article><article><span>Falhados</span><strong>{number(emails.failed)}</strong></article></div> : <div className="notice" role="alert">O estado da fila de email não está disponível.</div>}
      <div className="document-actions"><form action={activateNotificationEmails}><button className="btn primary" type="submit">{emails?.scheduled ? "Actualizar ligação" : "Activar entrega automática"}</button></form>{emails?.failed ? <form action={retryNotificationEmails}><button className="btn" type="submit">Repetir falhados</button></form> : null}</div>
    </section>
  </div></main>;
}
