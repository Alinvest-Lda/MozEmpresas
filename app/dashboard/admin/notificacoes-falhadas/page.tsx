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
  searchParams?: Promise<{ result?: string; estado?: string }>;
}) {
  const params = await searchParams;
  const { supabase, authorized } = await getSuperAdminContext();
  if (!authorized) redirect("/login?next=/dashboard/admin/notificacoes-falhadas");

  const state = params?.estado === "revistas" ? "revistas" : "abertas";
  const query = supabase.from("notification_delivery_failures")
    .select("id,source_module,source_function,resource_type,resource_id,sqlstate_code,occurred_at,acknowledged_at,acknowledgement_note")
    .order("occurred_at", { ascending: false }).limit(100);
  const { data, error } = await (state === "revistas" ? query.not("acknowledged_at", "is", null) : query.is("acknowledged_at", null));
  const failures = (data ?? []) as Failure[];

  return <main className="dashboard-main"><div className="dashboard-content">
    <header className="dashboard-section-head">
      <div><span className="dashboard-kicker">Centro de controlo · Notificações</span>
        <h1>Falhas de entrega de notificações</h1>
        <p>Registos técnicos de notificações internas cuja gravação não foi concluída. Não são armazenados conteúdos de mensagens, destinatários ou segredos.</p>
      </div>
    </header>
    {params?.result === "success" ? <p className="notice" role="status">Falha marcada como revista.</p> : null}
    {params?.result === "error" || params?.result === "stale" ? <p className="notice" role="alert">Não foi possível actualizar o registo. Actualize a página e confirme se já foi tratado.</p> : null}
    <nav aria-label="Filtro de falhas" className="admin-filter-nav">
      <a href="/dashboard/admin/notificacoes-falhadas">Por rever</a>
      <a href="/dashboard/admin/notificacoes-falhadas?estado=revistas">Revistas</a>
    </nav>
    {error ? <div className="notice" role="alert">Não foi possível consultar os registos de falha. A informação não será apresentada como se estivesse vazia.</div>
      : failures.length ? <div className="admin-request-list">
        {failures.map((item) => <article className="admin-request-card" key={item.id}>
          <div className="admin-request-main">
            <div className="admin-request-meta"><span>{item.source_module}</span><span>{item.resource_type}</span><span>SQLSTATE {item.sqlstate_code}</span></div>
            <h2>{item.source_function}</h2>
            <p>Registo: <code>{item.resource_id}</code></p>
            <small>Ocorrida em {dateLabel(item.occurred_at)}</small>
            {item.acknowledged_at ? <p>Revista em {dateLabel(item.acknowledged_at)}. Nota: {item.acknowledgement_note}</p> : null}
          </div>
          {!item.acknowledged_at ? <form action={acknowledgeNotificationDeliveryFailure} className="admin-inline-form">
            <input type="hidden" name="failure_id" value={item.id} />
            <label htmlFor={"note-"+item.id}>Registo da análise (8–500 caracteres)</label>
            <textarea id={"note-"+item.id} name="note" minLength={8} maxLength={500} required rows={2} placeholder="Descreva a verificação ou acção tomada" />
            <button className="btn secondary" type="submit">Marcar como revista</button>
          </form> : null}
        </article>)}
      </div> : <div className="admin-request-empty"><strong>Não existem falhas neste filtro.</strong><p>O histórico apresenta até 100 registos recentes.</p></div>}
  </div></main>;
}
