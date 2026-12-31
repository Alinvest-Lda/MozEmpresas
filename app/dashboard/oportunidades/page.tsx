export const dynamic = "force-dynamic";

import { AttachmentInput } from "@/components/attachment-input";
import Link from "next/link";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { opportunityTypeLabel, opportunityTypeLabels } from "@/lib/opportunities/types";
import { completeDraftOpportunity, createOpportunity, updateOpportunity, updateOpportunityStatus } from "@/lib/opportunities/actions";

const dateTimeLocal = (value: string | null) => value ? new Date(value).toLocaleString("sv-SE", { timeZone: "Africa/Maputo", hour12: false }).replace(" ", "T").slice(0, 16) : "";

const statusLabels: Record<string, string> = {
  DRAFT: "Rascunho",
  PUBLISHED: "Publicada",
  CLOSED: "Encerrada",
  ARCHIVED: "Arquivada",
};

export default async function MyOpportunities({
  searchParams,
}: {
  searchParams?: Promise<{ publish?: string; status?: string; edit?: string; page?: string }>;
}) {
  const params = await searchParams;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login?next=/dashboard/oportunidades");

  const pageSize = 20;
  const requestedPage = Math.max(1, Math.min(10000, Number.parseInt(params?.page ?? "1", 10) || 1));
  const opportunityQuery = () => supabase
    .from("opportunities")
    .select("id,title,slug,type,status,organization,location,description,requirements,opens_at,closes_at,created_at", { count: "exact" })
    .eq("owner_id", user.id)
    .order("created_at", { ascending: false });
  let currentPage = requestedPage;
  let opportunitiesResult = await opportunityQuery().range((currentPage - 1) * pageSize, currentPage * pageSize - 1);
  const opportunitiesCount = opportunitiesResult.count ?? 0;
  const pageCount = Math.max(1, Math.ceil(opportunitiesCount / pageSize));
  if (currentPage > pageCount) {
    currentPage = pageCount;
    opportunitiesResult = await opportunityQuery().range((currentPage - 1) * pageSize, currentPage * pageSize - 1);
  }
  const [{ data: profile }] = await Promise.all([
    supabase.from("profiles").select("full_name").eq("id", user.id).maybeSingle(),
  ]);
  const opportunities = opportunitiesResult.data;
  const opportunitiesError = opportunitiesResult.error;
  const opportunityIds = (opportunities ?? []).map((item) => item.id);
  const { data: lifecycleEvents, error: lifecycleEventsError } = opportunityIds.length
    ? await supabase.from("opportunity_events").select("id,opportunity_id,event_type,old_status,new_status,action_reason,created_at").in("opportunity_id", opportunityIds).order("created_at", { ascending: false })
    : { data: [], error: null };
  const { data: applicationRows } = opportunityIds.length
    ? await supabase.from("opportunity_applications").select("opportunity_id").in("opportunity_id", opportunityIds).neq("status", "WITHDRAWN").limit(1000)
    : { data: [] };
  const applicationCounts = new Map<string, number>();
  for (const row of applicationRows ?? []) applicationCounts.set(row.opportunity_id, (applicationCounts.get(row.opportunity_id) ?? 0) + 1);
  const pageHref = (page: number) => "/dashboard/oportunidades?page=" + page;
  const eventsByOpportunity = new Map<string, any[]>();
  for (const event of lifecycleEvents ?? []) {
    const list = eventsByOpportunity.get(event.opportunity_id) ?? [];
    list.push(event);
    eventsByOpportunity.set(event.opportunity_id, list);
  }
  const feedback: Record<string, { kind: "success" | "error" | "warning"; message: string }> = {
    success: { kind: "success", message: "Oportunidade publicada." },
    "attachments-error": { kind: "warning", message: "A oportunidade ficou guardada como rascunho porque não foi possível anexar todos os ficheiros. Corrija os anexos antes de publicar." },
    deadline: { kind: "warning", message: "A oportunidade está fora da janela de publicação definida. Ajuste as datas antes de concluir a publicação." },
    "edit-updated": { kind: "success", message: "Conteúdo da oportunidade actualizado." },
    "edit-error": { kind: "error", message: "Não foi possível actualizar o conteúdo da oportunidade. Verifique os campos e tente novamente." },
    "edit-attachments-error": { kind: "warning", message: "O conteúdo foi actualizado, mas os novos anexos não foram guardados. Tente anexá-los novamente." },
    updated: { kind: "success", message: "Estado da oportunidade actualizado." },
    unchanged: { kind: "warning", message: "A oportunidade já se encontra nesse estado." },
    error: { kind: "error", message: "Não foi possível concluir a operação. Verifique os campos e tente novamente." },
    forbidden: { kind: "error", message: "Não tem permissão para alterar esta oportunidade." },
    "invalid-transition": { kind: "error", message: "A transição solicitada não é permitida para o estado actual." },
  };
  const messageKey = params?.publish === "success" ? "success" : params?.publish === "attachments-error" ? "attachments-error" : params?.publish === "deadline" ? "deadline" : params?.publish === "error" ? "error" : params?.edit ? "edit-" + params.edit : params?.status;
  const notice = messageKey ? feedback[messageKey] : null;

  return (
    <main className="dashboard-main">
      <div className="dashboard-content">
        <header className="dashboard-topbar">
          <div className="dashboard-welcome">
            <span className="dashboard-kicker">Operação · Oportunidades</span>
            <h1>Oportunidades</h1>
            <p>Publique oportunidades, analise as candidaturas recebidas e responda a cada candidato.</p>
          </div>
        </header>

        {notice && <p role="status" className={notice.kind === "success" ? "account-success" : notice.kind === "warning" ? "notice" : "form-error"}>{notice.message}</p>}

        <section className="dashboard-section">
          <div className="dashboard-section-head">
            <div>
              <span className="dashboard-kicker">Nova publicação</span>
              <h2>Publicar oportunidade</h2>
              <p>Inclua datas realistas e os requisitos essenciais para que os interessados possam avaliar a oportunidade.</p>
            </div>
          </div>
          <form action={createOpportunity} className="business-form-grid opportunity-form">
            <label>Título<input name="title" required minLength={4} maxLength={180} placeholder="Ex.: Programa de apoio a novas empresas" /></label>
            <label>Tipo<select name="type" required defaultValue=""><option value="" disabled>Escolha o tipo</option>{Object.entries(opportunityTypeLabels).map(([value,label]) => <option key={value} value={value}>{label}</option>)}</select></label>
            <label>Organização / entidade<input name="organization" maxLength={180} defaultValue={profile?.full_name || ""} placeholder="Nome da entidade responsável" /></label>
            <label>Localização<input name="location" maxLength={180} placeholder="Província, cidade ou remoto" /></label>
            <label>Data de abertura<input type="datetime-local" name="opens_at" /></label>
            <label>Data de encerramento<input type="datetime-local" name="closes_at" /></label>
            <label className="form-full">Descrição<textarea name="description" required minLength={10} maxLength={10000} rows={5} placeholder="Explique o objectivo, o âmbito e o que está a ser solicitado." /></label>
            <label className="form-full">Requisitos / instruções<input name="requirements" maxLength={5000} placeholder="Documentos, critérios ou passos para participar" /></label>
            <label className="form-full">Documentos de apoio<AttachmentInput name="attachments" multiple accept=".pdf,.doc,.docx,.xls,.xlsx,.png,.jpg,.jpeg,.webp" /><small>Opcional. Até 10 ficheiros, num total de 4 MB por envio.</small></label>
            <div className="form-full"><button className="btn primary" type="submit">Publicar oportunidade</button></div>
          </form>
        </section>

        <section className="dashboard-section">
          <div className="dashboard-section-head">
            <div><span className="dashboard-kicker">As suas publicações</span><h2>Histórico de oportunidades</h2><p>Altere o estado quando a oportunidade deixar de aceitar respostas ou já não estiver activa.</p></div>
            <Link href="/dashboard/candidaturas" className="text-link">As minhas candidaturas →</Link>
            <Link href="/oportunidades" className="text-link">Ver oportunidades públicas →</Link>
          </div>
          {opportunitiesError ? <p className="notice" role="alert">Não foi possível carregar o histórico das suas oportunidades. Tente novamente; os registos não foram apresentados como vazios.</p> : opportunities?.length ? (
            <div className="opportunity-list">
              {opportunities.map((item) => (
                <article className="opportunity-list-item" key={item.id}>
                  <div>
                    <span className="dashboard-kicker">{opportunityTypeLabel(item.type)} · {statusLabels[item.status] || item.status}</span>
                    <strong>{item.title}</strong>
                    <small>{item.organization || "Entidade não indicada"}{item.location ? " · " + item.location : ""}</small>
                    <small>{item.closes_at ? "Encerra em " + new Date(item.closes_at).toLocaleString("pt-MZ") : "Sem data de encerramento"}</small>
                    <details className="opportunity-history"><summary>Histórico ({(eventsByOpportunity.get(item.id) ?? []).length})</summary><ol>{(eventsByOpportunity.get(item.id) ?? []).map((event) => <li key={event.id}><strong>{event.event_type === "CREATED" ? "Publicação criada" : event.event_type === "BASELINE" ? "Histórico inicial" : "Estado actualizado"}</strong><span>{event.old_status ? (statusLabels[event.old_status] || event.old_status) + " → " : ""}{statusLabels[event.new_status] || event.new_status}</span><small>{new Date(event.created_at).toLocaleString("pt-MZ")}</small>{event.action_reason ? <small>Justificação: {event.action_reason}</small> : null}</li>)}</ol></details>
                  </div>
                  <div className="opportunity-list-actions">
                    {item.status !== "DRAFT" && <Link href={"/dashboard/oportunidades/" + item.id + "/candidaturas"} className="text-link">Candidaturas recebidas{applicationCounts.get(item.id) ? " (" + applicationCounts.get(item.id) + ")" : ""} →</Link>}
                    {item.status === "PUBLISHED" && <Link href={"/oportunidades/" + item.slug} className="text-link">Ver publicação →</Link>}
                    {item.status !== "ARCHIVED" && <details className="opportunity-history"><summary>Editar oportunidade</summary><form action={updateOpportunity} className="business-form" encType="multipart/form-data"><input type="hidden" name="opportunity_id" value={item.id} /><label>Título<input name="title" defaultValue={item.title} required minLength={4} maxLength={180} /></label><label>Tipo<select name="type" defaultValue={item.type}>{Object.hasOwn(opportunityTypeLabels, item.type) ? null : <option value={item.type}>{opportunityTypeLabel(item.type)}</option>}{Object.entries(opportunityTypeLabels).map(([value,label]) => <option key={value} value={value}>{label}</option>)}</select></label><label>Organização<input name="organization" defaultValue={item.organization || ""} maxLength={180} /></label><label>Localização<input name="location" defaultValue={item.location || ""} maxLength={180} /></label><label>Abertura<input type="datetime-local" name="opens_at" defaultValue={dateTimeLocal(item.opens_at)} /></label><label>Encerramento<input type="datetime-local" name="closes_at" defaultValue={dateTimeLocal(item.closes_at)} /></label><label>Descrição<textarea name="description" rows={5} defaultValue={item.description} required minLength={10} maxLength={10000} /></label><label>Requisitos / instruções<textarea name="requirements" rows={3} defaultValue={item.requirements || ""} maxLength={5000} /></label><label>Novos anexos<AttachmentInput name="attachments" multiple accept=".pdf,.doc,.docx,.xls,.xlsx,.png,.jpg,.jpeg,.webp" /></label><button className="btn secondary" type="submit">Guardar alterações</button></form></details>}
                    {item.status === "DRAFT" && <form action={completeDraftOpportunity} encType="multipart/form-data"><input type="hidden" name="opportunity_id" value={item.id} /><label className="field-label">Anexar documentos pendentes<AttachmentInput name="attachments" multiple accept=".pdf,.doc,.docx,.xls,.xlsx,.png,.jpg,.jpeg,.webp" /></label><button className="btn primary" type="submit">Concluir e publicar</button></form>}
                    {item.status === "PUBLISHED" && <form action={updateOpportunityStatus}><input type="hidden" name="opportunity_id" value={item.id} /><input type="hidden" name="status" value="CLOSED" /><button className="btn secondary" type="submit">Encerrar</button></form>}
                    {item.status === "CLOSED" && <form action={updateOpportunityStatus}><input type="hidden" name="opportunity_id" value={item.id} /><input type="hidden" name="status" value="PUBLISHED" /><button className="btn secondary" type="submit">Reabrir</button></form>}
                    {item.status !== "ARCHIVED" && <form action={updateOpportunityStatus}><input type="hidden" name="opportunity_id" value={item.id} /><input type="hidden" name="status" value="ARCHIVED" /><button className="text-link" type="submit">Arquivar</button></form>}
                  </div>
                </article>
              ))}
            </div>
          ) : (
            <div className="empty"><p>Ainda não publicou oportunidades. A primeira publicação ficará registada aqui.</p></div>
          )}
          {lifecycleEventsError ? <p className="notice" role="alert">O histórico de alterações não está disponível neste momento; as oportunidades continuam visíveis.</p> : null}
          {!opportunitiesError && opportunitiesCount > pageSize ? (
            <nav className="admin-request-form" aria-label="Paginação do histórico de oportunidades">
              <span className="muted">Página {currentPage} de {pageCount} · {opportunitiesCount.toLocaleString("pt-MZ")} oportunidades</span>
              {currentPage > 1 ? <Link className="btn" href={pageHref(currentPage - 1)}>Anterior</Link> : null}
              {currentPage < pageCount ? <Link className="btn" href={pageHref(currentPage + 1)}>Seguinte</Link> : null}
            </nav>
          ) : null}
        </section>
      </div>
      <style>{`.opportunity-history{margin-top:8px;font-size:12px}.opportunity-history summary{cursor:pointer;font-weight:700}.opportunity-history ol{display:grid;gap:5px;margin:8px 0;padding-left:18px}.opportunity-history li{display:grid;gap:2px}.opportunity-history li small{color:var(--muted,#687572)}`}</style>
    </main>
  );
}
