export const dynamic = "force-dynamic";

import { redirect } from "next/navigation";
import { Input, Select } from "@/components/ui";
import { getPlatformPermissionContext, PLATFORM_ROLE_PERMISSIONS } from "@/lib/auth/platform-permissions";
import { getSupportTicketTransitions } from "@/lib/support/state-machine";
import { formatElapsedHours, getSupportFirstResponseMetrics } from "@/lib/support/sla";
import { assignSupportTicket, replySupportAsStaff, updateSupportTicketPriority, updateSupportTicketStatus } from "@/lib/support/admin-actions";
import styles from "./suporte.module.css";

const areas = ["", "Técnico", "Comercial", "Conta e acessos", "Pagamentos e créditos", "Publicidade", "Serviços MozEmpresas"];
const statuses = ["", "OPEN", "IN_PROGRESS", "WAITING_USER", "RESOLVED", "CLOSED"];
const statusLabels: Record<string, string> = { OPEN: "Aberto", IN_PROGRESS: "Em atendimento", WAITING_USER: "Aguarda utilizador", RESOLVED: "Resolvido", CLOSED: "Fechado" };
const priorityLabels: Record<string, string> = { LOW: "Baixa", NORMAL: "Normal", MEDIUM: "Média", HIGH: "Alta", URGENT: "Urgente" };
type SearchParams = Promise<{ area?: string; status?: string; business?: string; subject?: string; priority?: string; assigned?: string; result?: string; page?: string }>;

export default async function AdminSupport({ searchParams }: { searchParams?: SearchParams }) {
  const p = searchParams ? await searchParams : {};
  const result = ["success", "error", "stale", "partial"].includes(p.result ?? "") ? p.result ?? "" : "";
  const area = areas.includes(p.area ?? "") ? p.area ?? "" : "";
  const status = statuses.includes(p.status ?? "") ? p.status ?? "" : "";
  const subject = (p.subject ?? "").trim().slice(0, 100);
  const priorities = ["LOW", "NORMAL", "MEDIUM", "HIGH", "URGENT"];
  const priority = priorities.includes(p.priority ?? "") ? p.priority ?? "" : "";
  const assigned = p.assigned === "mine" || p.assigned === "unassigned" ? p.assigned : "";
  const pageSize = 50;
  const requestedPage = Number.parseInt(p.page ?? "1", 10);
  const currentPage = Number.isFinite(requestedPage) ? Math.max(1, Math.min(10000, requestedPage)) : 1;
  const from = (currentPage - 1) * pageSize;
  const { supabase, authorized, user } = await getPlatformPermissionContext("support.manage");
  if (!authorized || !user) redirect("/dashboard/admin");

  const businessSearch = (p.business ?? "").trim().slice(0, 120);
  const isBusinessId = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(businessSearch);
  const { data: matchingBusinesses, error: businessSearchError } = businessSearch && !isBusinessId
    ? await supabase.from("businesses").select("id").ilike("name", "%" + businessSearch.replace(/[%_,]/g, " ") + "%").limit(100)
    : { data: [], error: null };
  let query = supabase.from("support_tickets").select("id,user_id,business_id,area,subject,status,priority,assigned_to,created_at,updated_at", { count: "exact" }).order("updated_at", { ascending: false }).range(from, from + pageSize - 1);
  if (area) query = query.eq("area", area);
  if (status) query = query.eq("status", status);
  if (priority) query = query.eq("priority", priority);
  if (assigned === "mine") query = query.eq("assigned_to", user.id);
  if (assigned === "unassigned") query = query.is("assigned_to", null);
  if (businessSearch) {
    if (isBusinessId) query = query.eq("business_id", businessSearch);
    else if (businessSearchError) query = query.eq("business_id", "00000000-0000-4000-8000-000000000000");
    else {
      const matchingIds = (matchingBusinesses ?? []).map(b => b.id);
      query = matchingIds.length ? query.in("business_id", matchingIds) : query.eq("business_id", "00000000-0000-4000-8000-000000000000");
    }
  }
  if (subject) query = query.ilike("subject", "%" + subject.replace(/[%_,]/g, " ") + "%");
  const { data: tickets, error: ticketQueryError, count } = await query;
  const error = ticketQueryError || businessSearchError;
  const rows = tickets ?? [];
  const totalTickets = count ?? 0;
  const totalPages = Math.max(1, Math.ceil(totalTickets / pageSize));
  const pageParams = new URLSearchParams();
  if (area) pageParams.set("area", area);
  if (status) pageParams.set("status", status);
  if (p.business) pageParams.set("business", p.business);
  if (subject) pageParams.set("subject", subject);
  if (priority) pageParams.set("priority", priority);
  if (assigned) pageParams.set("assigned", assigned);
  const pageHref = (n: number) => { const params = new URLSearchParams(pageParams); params.set("page", String(n)); return "/dashboard/admin/suporte?" + params.toString(); };
  const businessIds = [...new Set(rows.map(t => t.business_id).filter((id): id is string => Boolean(id)))];
  const userIds = [...new Set(rows.map(t => t.user_id))];
  const [{ data: businesses, error: businessesError }, { data: requesters, error: profilesError }] = await Promise.all([
    businessIds.length ? supabase.from("businesses").select("id,name").in("id", businessIds) : Promise.resolve({ data: [], error: null }),
    userIds.length ? supabase.rpc("admin_resolve_user_identities", { p_user_ids: userIds }) : Promise.resolve({ data: [], error: null }),
  ]);
  const ids = rows.map(t => t.id);
  const [{ data: events, error: eventsError }, { data: staffRows, error: staffError }] = await Promise.all([
    ids.length ? supabase.from("support_ticket_events").select("id,ticket_id,event_type,old_status,new_status,old_priority,new_priority,old_assigned_to,new_assigned_to,action_reason,created_at").in("ticket_id", ids).order("created_at", { ascending: false }) : Promise.resolve({ data: [], error: null }),
    supabase.rpc("admin_list_platform_staff"),
  ]);
  const staff = ((staffRows ?? []) as { user_id: string; full_name: string | null; role: string; active: boolean }[]).map((member) => ({
    id: member.user_id,
    full_name: member.full_name,
    assignable: member.active && (PLATFORM_ROLE_PERMISSIONS[member.role] ?? []).includes("support.manage"),
  }));
  const { data: messages, error: messagesError } = ids.length ? await supabase.from("support_messages").select("id,ticket_id,sender_role,body,created_at").in("ticket_id", ids).order("created_at", { ascending: true }) : { data: [], error: null };
  const supportDataError = Boolean(error || businessesError || profilesError || eventsError || staffError || messagesError);
  const openCount = rows.filter(t => t.status === "OPEN").length;
  const activeCount = rows.filter(t => t.status === "IN_PROGRESS").length;
  const waitingCount = rows.filter(t => t.status === "WAITING_USER").length;
  const urgentCount = rows.filter(t => ["URGENT", "HIGH"].includes(String(t.priority ?? "").toUpperCase()) && !["RESOLVED", "CLOSED"].includes(t.status ?? "")).length;
  const businessOptions = businesses ?? [];
  const awaitingFirstResponse = supportDataError ? null : rows.filter((ticket) => {
    if (["RESOLVED", "CLOSED"].includes(ticket.status ?? "")) return false;
    const ticketMessages = (messages ?? []).filter((message) => message.ticket_id === ticket.id);
    return !getSupportFirstResponseMetrics({ createdAt: ticket.created_at, messages: ticketMessages }).completed;
  }).length;

  return (
    <main className={`dashboard-main admin-workspace ${styles.page}`}>
      <div className={`dashboard-content ${styles.content}`}>
        <header className={styles.hero}>
          <div className={styles.heroCopy}><span className={styles.eyebrow}>Operação interna</span><h1>Central de suporte</h1><p>Organize os pedidos de assistência, acompanhe o histórico de conversas e responda aos utilizadores num único espaço.</p></div>
          <div className={styles.heroSummary}><span>Registos carregados</span><strong>{error ? "—" : totalTickets}</strong><small>{error ? "Total indisponível" : `${pageSize} registos por página`}</small></div>
          <span className={styles.heroMark} aria-hidden="true">?</span>
        </header>

        {result ? <div className={`${styles.notice} ${result === "error" ? styles.noticeError : ""}`} role={result === "error" ? "alert" : "status"}>{result === "success" ? "Operação concluída com sucesso." : result === "stale" ? "O atendimento foi actualizado por outra operação. Actualize a página e reveja o estado antes de repetir." : result === "partial" ? "A resposta foi registada, mas o estado mudou em simultâneo. Consulte o histórico; não envie a mesma resposta novamente." : "Não foi possível concluir a operação. Confirme o histórico antes de tentar novamente."}</div> : null}

        {supportDataError ? <div className={styles.notice} role="alert">Uma ou mais consultas do suporte falharam. Os indicadores podem estar incompletos e não são apresentados como totais fiáveis.</div> : null}
        <section className={styles.metrics} aria-label="Resumo da fila">
          <article><span>Em aberto</span><strong>{supportDataError ? "—" : openCount}</strong><small>Precisam de triagem</small></article>
          <article><span>Em atendimento</span><strong>{supportDataError ? "—" : activeCount}</strong><small>Em acompanhamento pelo backoffice</small></article>
          <article><span>A aguardar utilizador</span><strong>{supportDataError ? "—" : waitingCount}</strong><small>Resposta externa pendente</small></article>
          <article><span>Prioridade alta</span><strong>{supportDataError ? "—" : urgentCount}</strong><small>Alta ou urgente, não resolvidos</small></article>
          <article><span>Sem primeira resposta nesta página</span><strong>{awaitingFirstResponse === null ? "—" : awaitingFirstResponse}</strong><small>Pedidos activos desta página ainda sem resposta do backoffice</small></article>
        </section>

        <section className={styles.panel} aria-labelledby="support-filters-title">
          <div className={styles.panelHead}><div><span className={styles.kicker}>Pesquisa e triagem</span><h2 id="support-filters-title">Filtrar atendimentos</h2></div><span className={styles.muted}>Localize um pedido por área, estado, empresa ou assunto.</span></div>
          <form className={styles.filters} method="get">
            <label>Área<Select name="area" defaultValue={area}>{areas.map(a => <option key={a} value={a}>{a || "Todas as áreas"}</option>)}</Select></label>
            <label>Estado<Select name="status" defaultValue={status}>{statuses.map(s => <option key={s} value={s}>{s ? statusLabels[s] : "Todos os estados"}</option>)}</Select></label>
            <label>Empresa (nome)<Input name="business" defaultValue={businessSearch} maxLength={120} placeholder="Pesquisar pelo nome da empresa" /></label>
            <label>Assunto<Input name="subject" defaultValue={subject} maxLength={100} placeholder="Pesquisar por assunto" /></label>
            <label>Prioridade<Select name="priority" defaultValue={priority}><option value="">Todas as prioridades</option><option value="LOW">Baixa</option><option value="NORMAL">Normal</option><option value="MEDIUM">Média</option><option value="HIGH">Alta</option><option value="URGENT">Urgente</option></Select></label>
            <label>Responsável<Select name="assigned" defaultValue={assigned}><option value="">Todos os responsáveis</option><option value="mine">Atribuídos a mim</option><option value="unassigned">Sem responsável</option></Select></label>
            <div className={styles.filterActions}><button className="btn primary" type="submit">Aplicar filtros</button><a className={styles.clear} href="/dashboard/admin/suporte">Limpar</a></div>
          </form>
        </section>

        <section className={styles.queue} aria-labelledby="support-queue-title">
          <div className={styles.queueHead}><div><span className={styles.kicker}>Fila operacional</span><h2 id="support-queue-title">Atendimentos</h2><p>Conversas ordenadas pela actualização mais recente.</p></div><strong>{error ? "—" : rows.length} <span>{error ? "consulta indisponível" : `registos nesta página · ${totalTickets} no total`}</span></strong></div>
          {error ? <div className={styles.empty} role="alert"><strong>Não foi possível carregar a fila.</strong><p>Verifique a ligação à base de dados e tente novamente.</p></div> :
          rows.length ? <div className={styles.ticketList}>{rows.map(t => {
            const business = businessOptions.find(x => x.id === t.business_id)?.name || "Sem empresa associada";
            const profile = (requesters ?? []).find((x: any) => x.user_id === t.user_id)?.full_name || (requesters ?? []).find((x: any) => x.user_id === t.user_id)?.email || "Utilizador";
            const thread = (messages ?? []).filter(m => m.ticket_id === t.id);
            const statusKey = String(t.status ?? "");
            const priorityKey = String(t.priority ?? "NORMAL").toUpperCase();
            const firstResponseMetrics = getSupportFirstResponseMetrics({ createdAt: t.created_at, messages: thread });
            return <article className={styles.ticket} key={t.id}>
              <div className={styles.ticketTop}>
                <div className={styles.ticketIdentity}><div className={styles.ticketTitleLine}><span className={styles.areaTag}>{t.area || "Geral"}</span><span className={styles.ticketDate}>Actualizado {new Date(t.updated_at).toLocaleString("pt-MZ", { dateStyle: "medium", timeStyle: "short" })}</span></div><h3>{t.subject}</h3><p>{profile} <span>·</span> {business}</p><p className={styles.ticketAge}>Aberto há {Math.max(0, Math.floor((Date.now() - new Date(t.created_at).getTime()) / 86400000))} dia(s) · Última actualização há {Math.max(0, Math.floor((Date.now() - new Date(t.updated_at).getTime()) / 86400000))} dia(s)</p>
                <p className={styles.ticketAge} aria-label="Tempo de primeira resposta">{firstResponseMetrics.completed ? "Primeira resposta após " + formatElapsedHours(firstResponseMetrics.responseHours ?? 0) : "A aguardar primeira resposta · " + formatElapsedHours(firstResponseMetrics.elapsedHours) + " desde a abertura"}</p></div>
                <div className={styles.badges}><span className={`${styles.status} ${styles["status" + statusKey] || ""}`}>{statusLabels[statusKey] || statusKey || "Sem estado"}</span><span className={`${styles.priority} ${["HIGH", "URGENT"].includes(priorityKey) ? styles.priorityHigh : ""}`}>{priorityLabels[priorityKey] || priorityKey}</span></div>
              </div>
              <details className={styles.conversation} open={thread.length > 0}><summary>{thread.length} {thread.length === 1 ? "mensagem" : "mensagens"} no histórico <span>Ver conversa</span></summary><div className={styles.thread}>{thread.length ? thread.map(m => { const isUser = m.sender_role === "USER"; return <div className={`${styles.message} ${isUser ? styles.messageUser : styles.messageStaff}`} key={m.id}><div className={styles.messageMeta}><strong>{isUser ? "Utilizador" : "Backoffice"}</strong><time>{new Date(m.created_at).toLocaleString("pt-MZ", { dateStyle: "medium", timeStyle: "short" })}</time></div><p>{m.body}</p></div>; }) : <p className={styles.noMessages}>Ainda não existem mensagens neste atendimento.</p>}</div></details>
              {staffError ? <p className={styles.notice} role="alert">A lista de responsáveis não está disponível. A atribuição e a remoção de responsáveis foram desactivadas para evitar alterações com informação incompleta.</p> : <form action={assignSupportTicket} className={styles.moderationForm}><input type="hidden" name="ticket_id" value={t.id} /><label><span>Responsável interno</span><Select name="assigned_to" defaultValue={t.assigned_to || ""}><option value="">Sem responsável atribuído</option>{staff.filter(person => person.assignable || person.id === t.assigned_to).map(person => <option key={person.id} value={person.id}>{person.full_name || person.id.slice(0,8)}</option>)}</Select></label><label><span>Motivo da alteração (mín. 8 caracteres)</span><Input name="reason" required minLength={8} maxLength={500} placeholder="Justifique a atribuição ou remoção" /></label><button className="btn secondary" type="submit">Guardar responsável</button></form>}
              <form action={updateSupportTicketPriority} className={styles.moderationForm}>
                <input type="hidden" name="ticket_id" value={t.id} />
                <label><span>Prioridade</span><Select name="priority" defaultValue={priorityKey}>
                  {["LOW","NORMAL","MEDIUM","HIGH","URGENT"].map(value => <option key={value} value={value}>{priorityLabels[value]}</option>)}
                </Select></label>
                <label><span>Motivo da alteração de prioridade (mín. 8 caracteres)</span><Input name="reason" required minLength={8} maxLength={500} placeholder="Justifique a prioridade seleccionada" /></label>
                <button className="btn secondary" type="submit">Actualizar prioridade</button>
              </form>
              {eventsError ? <p className={styles.notice} role="alert">O histórico de alterações deste atendimento não está disponível. As decisões anteriores não podem ser confirmadas nesta consulta.</p> : <details className={styles.conversation}><summary>Histórico de alterações <span>{(events ?? []).filter(e => e.ticket_id === t.id).length} evento(s)</span></summary><div className={styles.thread}>{(events ?? []).filter(e => e.ticket_id === t.id).map(e => <div className={styles.message} key={e.id}><div className={styles.messageMeta}><strong>{e.event_type === "CREATED" ? "Atendimento criado" : e.event_type === "STATUS_CHANGED" ? "Estado alterado" : e.event_type === "PRIORITY_CHANGED" ? "Prioridade alterada" : e.event_type === "ASSIGNED" ? "Responsável atribuído" : "Responsável removido"}</strong><time>{new Date(e.created_at).toLocaleString("pt-MZ", { dateStyle: "medium", timeStyle: "short" })}</time></div><p>{e.action_reason ? "Motivo: " + e.action_reason + " · " : ""}{e.event_type === "STATUS_CHANGED" ? (statusLabels[e.old_status] || e.old_status) + " → " + (statusLabels[e.new_status] || e.new_status) : e.event_type === "ASSIGNED" || e.event_type === "UNASSIGNED" ? (staff.find(s => s.id === (e.new_assigned_to || e.old_assigned_to))?.full_name || "Equipa interna") : e.event_type === "PRIORITY_CHANGED" ? (priorityLabels[e.old_priority] || e.old_priority) + " → " + (priorityLabels[e.new_priority] || e.new_priority) : "Registo inicial"}</p></div>)}</div></details>}
              {getSupportTicketTransitions(statusKey).length ? <form action={updateSupportTicketStatus} className={styles.moderationForm}>
                <input type="hidden" name="ticket_id" value={t.id} />
                <label><span>Estado do atendimento</span><Select name="status" defaultValue=""><option value="" disabled>Escolher novo estado</option>{getSupportTicketTransitions(statusKey).map(nextStatus => <option key={nextStatus} value={nextStatus}>{statusLabels[nextStatus] || nextStatus}</option>)}</Select></label>
                <label><span>Motivo da alteração (mín. 8 caracteres)</span><Input name="reason" required minLength={8} maxLength={500} placeholder="Justifique a mudança de estado" /></label>
                <button className="btn secondary" type="submit">Actualizar estado</button>
              </form> : <p className={styles.noMessages}>Atendimento fechado. Não existem transições disponíveis.</p>}
              {statusKey !== "CLOSED" && statusKey !== "RESOLVED" ? messagesError ? <p className={styles.notice} role="alert">A conversa não pôde ser carregada. O envio de resposta foi temporariamente desactivado para evitar responder sem consultar o contexto ou duplicar uma mensagem.</p> : <form action={async (formData) => { "use server"; const outcome = await replySupportAsStaff(formData); redirect("/dashboard/admin/suporte?result=" + ("error" in outcome ? outcome.saved ? "partial" : "error" : "success")); }} className={styles.reply}>
                <input type="hidden" name="ticket_id" value={t.id} /><label htmlFor={`reply-${t.id}`}>Resposta do backoffice</label><div className={styles.replyRow}><textarea id={`reply-${t.id}`} name="body" placeholder="Escreva uma resposta clara para o utilizador…" required maxLength={5000} rows={2} /><button className="btn primary" type="submit">Enviar resposta</button></div>
              </form> : null}
            </article>;
          })}</div> : <div className={styles.empty}><strong>Nenhum atendimento encontrado</strong><p>Experimente remover alguns filtros ou pesquisar por outro assunto.</p></div>}
          {totalTickets > pageSize ? <nav aria-label="Paginação dos atendimentos" className={styles.pagination}><span>Página {currentPage} de {totalPages}</span><div>{currentPage > 1 ? <a className="btn secondary" href={pageHref(currentPage - 1)}>Anterior</a> : null}{currentPage < totalPages ? <a className="btn secondary" href={pageHref(currentPage + 1)}>Seguinte</a> : null}</div></nav> : null}
        </section>
      </div>
    </main>
  );
}
