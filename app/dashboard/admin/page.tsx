import { codeLabel } from "@/lib/ui/labels";
export const dynamic = "force-dynamic";

import { assignPlatformServiceRequest, updatePlatformServiceRequest } from "@/lib/services/actions";
import AdminAnalytics from "./admin-analytics";
import { getSuperAdminContext } from "@/lib/auth/super-admin";
import { createSuperAdminReadClient } from "@/lib/admin/super-admin-read";
import { redirect } from "next/navigation";
import { StaffHome } from "@/components/admin/staff-home";
import { getCurrentPlatformRole, PLATFORM_ROLE_PERMISSIONS } from "@/lib/auth/platform-permissions";
import { Button, Field, Input, Select } from "@/components/ui";
 
const adminServiceTransitions: Record<string, string[]> = {
  REQUESTED: ["UNDER_REVIEW", "CANCELLED"],
  UNDER_REVIEW: ["QUOTED", "CANCELLED"],
  QUOTED: ["CANCELLED"],
  ACCEPTED: ["IN_PROGRESS", "CANCELLED"],
  IN_PROGRESS: ["COMPLETED", "CANCELLED"],
  COMPLETED: [],
  CANCELLED: [],
};

const statuses = [
  ["REQUESTED", "Recebido"],
  ["UNDER_REVIEW", "Em análise"],
  ["QUOTED", "Orçamentado"],
  ["ACCEPTED", "Aceite"],
  ["IN_PROGRESS", "Em execução"],
  ["COMPLETED", "Concluído"],
  ["CANCELLED", "Cancelado"],
] as const;

type SearchParams = Promise<{ result?: string; action?: string; alerta?: string; estado?: string; responsavel?: string; pagina?: string }>;
type PlatformStaffRow = { user_id: string; full_name: string; role: string; active: boolean };

export default async function AdminPage({ searchParams }: { searchParams?: SearchParams }) {
  const params = await searchParams;
  const result = params?.result === "success" || params?.result === "error" ? params.result : "";
  const action = ["business", "listing", "service"].includes(params?.action ?? "") ? params?.action ?? "" : "";
  const staleOnly = params?.alerta === "sem-actualizacao";
  const expiredQuotesOnly = params?.alerta === "orcamentos-expirados";
  const selectedStatus = statuses.some(([value]) => value === params?.estado) ? params?.estado ?? "ALL" : "ALL";
  const selectedAssignee = params?.responsavel === "mine" || params?.responsavel === "unassigned" ? params.responsavel : "ALL";
  const requestPage = Math.max(1, Math.min(10000, Number.parseInt(params?.pagina ?? "1", 10) || 1));
  const requestPageSize = 15;
  const { supabase, authorized, user } = await getSuperAdminContext();
  if (!user) redirect("/login?next=/dashboard/admin");
  // The layout has already required platform.dashboard.view; each linked area checks its own permission.
  if (!authorized) {
    const role = await getCurrentPlatformRole();
    return <StaffHome supabase={supabase} permissions={PLATFORM_ROLE_PERMISSIONS[role ?? ""] ?? []} />;
  }
  const adminRead = createSuperAdminReadClient(authorized);

  const now = new Date();
  const nowIso = now.toISOString();
  const staleCutoff = new Date(now.getTime() - 7 * 24 * 60 * 60 * 1000).toISOString();
  let serviceRequestsQuery = supabase.from("service_requests").select("id,status,fee_exempt,requested_price,quote_expires_at,currency,notes,created_at,updated_at,requester_user_id,requester_business_id,assigned_to,assigned_at,platform_services(name),businesses:requester_business_id(name)", { count: "exact" }).order("created_at", { ascending: false });
  if (staleOnly) serviceRequestsQuery = serviceRequestsQuery.in("status", ["REQUESTED", "UNDER_REVIEW", "QUOTED", "ACCEPTED", "IN_PROGRESS"]).lt("updated_at", staleCutoff);
  if (expiredQuotesOnly) serviceRequestsQuery = serviceRequestsQuery.eq("status", "QUOTED").lt("quote_expires_at", nowIso);
  if (selectedStatus !== "ALL") serviceRequestsQuery = serviceRequestsQuery.eq("status", selectedStatus);
  if (selectedAssignee === "mine") serviceRequestsQuery = serviceRequestsQuery.eq("assigned_to", user.id);
  if (selectedAssignee === "unassigned") serviceRequestsQuery = serviceRequestsQuery.is("assigned_to", null);
  const [
    requestsResult,
    newRequestsResult,
    reviewRequestsResult,
    acceptedRequestsResult,
    inProgressRequestsResult,
    draftListingsResult,
    expiredOpportunitiesResult,
    pendingBusinessCampaignsResult,
    pendingPartnerCampaignsResult,
    expiredBusinessCampaignsResult,
    expiredPartnerCampaignsResult,
    staleServiceRequestsResult,
    myAssignedRequestsResult,
    unassignedRequestsResult,
    expiredQuotesResult,
  ] = await Promise.all([
    serviceRequestsQuery.range((requestPage - 1) * requestPageSize, requestPage * requestPageSize - 1),
    supabase.from("service_requests").select("id", { count: "exact", head: true }).eq("status", "REQUESTED"),
    supabase.from("service_requests").select("id", { count: "exact", head: true }).eq("status", "UNDER_REVIEW"),
    supabase.from("service_requests").select("id", { count: "exact", head: true }).eq("status", "ACCEPTED"),
    supabase.from("service_requests").select("id", { count: "exact", head: true }).eq("status", "IN_PROGRESS"),
    supabase.from("listings").select("id", { count: "exact", head: true }).eq("status", "DRAFT"),
    supabase.from("opportunities").select("id", { count: "exact", head: true }).eq("status", "PUBLISHED").lt("closes_at", nowIso),
    supabase.from("business_promotions").select("id", { count: "exact", head: true }).eq("status", "PENDING"),
    adminRead.from("partner_ad_campaigns").select("id", { count: "exact", head: true }).eq("status", "REQUESTED"),
    supabase.from("business_promotions").select("id", { count: "exact", head: true }).eq("status", "ACTIVE").lt("ends_at", nowIso),
    adminRead.from("partner_ad_campaigns").select("id", { count: "exact", head: true }).eq("status", "ACTIVE").lt("ends_at", nowIso),
    supabase.from("service_requests").select("id", { count: "exact", head: true }).in("status", ["REQUESTED", "UNDER_REVIEW", "QUOTED", "ACCEPTED", "IN_PROGRESS"]).lt("updated_at", staleCutoff),
    supabase.from("service_requests").select("id", { count: "exact", head: true }).eq("assigned_to", user.id).in("status", ["REQUESTED", "UNDER_REVIEW", "QUOTED", "ACCEPTED", "IN_PROGRESS"]),
    supabase.from("service_requests").select("id", { count: "exact", head: true }).is("assigned_to", null).in("status", ["REQUESTED", "UNDER_REVIEW", "QUOTED", "ACCEPTED", "IN_PROGRESS"]),
    supabase.from("service_requests").select("id", { count: "exact", head: true }).eq("status", "QUOTED").lt("quote_expires_at", nowIso),
  ]);
  const { data: platformStaff, error: platformStaffError } = await supabase.rpc("admin_list_platform_staff_governance");
  const platformStaffRows = (platformStaff ?? []) as PlatformStaffRow[];
  const staffNames = new Map(platformStaffRows.map((staff) => [staff.user_id, staff.full_name]));
  const requests = requestsResult.data;
  const newRequests = newRequestsResult.count;
  const reviewRequests = reviewRequestsResult.count;
  const acceptedRequests = acceptedRequestsResult.count;
  const inProgressRequests = inProgressRequestsResult.count;
  const draftListings = draftListingsResult.count;
  const expiredOpportunities = expiredOpportunitiesResult.count;
  const pendingBusinessCampaigns = pendingBusinessCampaignsResult.count;
  const pendingPartnerCampaigns = pendingPartnerCampaignsResult.count;
  const expiredBusinessCampaigns = expiredBusinessCampaignsResult.count;
  const expiredPartnerCampaigns = expiredPartnerCampaignsResult.count;
  const staleServiceRequests = staleServiceRequestsResult.count;
  const myAssignedRequests = myAssignedRequestsResult.count;
  const unassignedRequests = unassignedRequestsResult.count;
  const expiredQuotes = expiredQuotesResult.count;
  const adminDataError = [requestsResult, newRequestsResult, reviewRequestsResult, acceptedRequestsResult, inProgressRequestsResult, draftListingsResult, expiredOpportunitiesResult, pendingBusinessCampaignsResult, pendingPartnerCampaignsResult, expiredBusinessCampaignsResult, expiredPartnerCampaignsResult, staleServiceRequestsResult, myAssignedRequestsResult, unassignedRequestsResult, expiredQuotesResult].some((query) => Boolean(query.error));

  const statusLabel = new Map(statuses);
  const requestPriority = new Map(statuses.map(([value], index) => [value, index]));
  const prioritizedRequests = [...(requests ?? [])].sort((a, b) =>
    (requestPriority.get(a.status as typeof statuses[number][0]) ?? 99) -
    (requestPriority.get(b.status as typeof statuses[number][0]) ?? 99) ||
    new Date(b.created_at).getTime() - new Date(a.created_at).getTime()
  );
  const requestTotal = requestsResult.error ? null : requestsResult.count ?? 0;
  const requestPageCount = Math.max(1, Math.ceil((requestTotal ?? 0) / requestPageSize));
  const requestFilterParams = new URLSearchParams();
  if (staleOnly) requestFilterParams.set("alerta", "sem-actualizacao");
  if (expiredQuotesOnly) requestFilterParams.set("alerta", "orcamentos-expirados");
  if (selectedStatus !== "ALL") requestFilterParams.set("estado", selectedStatus);
  if (selectedAssignee !== "ALL") requestFilterParams.set("responsavel", selectedAssignee);
  const requestPageHref = (page: number) => `/dashboard/admin?${[requestFilterParams.toString(), `pagina=${page}`].filter(Boolean).join("&")}#pedidos-servico`;
  const serviceRequestIds = (requests ?? []).map((request) => request.id);
  const { data: serviceAdminEvents, error: serviceAdminEventsError } = serviceRequestIds.length
    ? await supabase.from("service_request_admin_events").select("id,service_request_id,event_type,old_status,new_status,old_requested_price,new_requested_price,old_quote_expires_at,new_quote_expires_at,old_assigned_to,new_assigned_to,action_reason,created_at").in("service_request_id", serviceRequestIds).order("created_at", { ascending: false })
    : { data: [], error: null };
  const serviceEventsByRequest = new Map<string, typeof serviceAdminEvents>();
  for (const event of serviceAdminEvents ?? []) {
    const existing = serviceEventsByRequest.get(event.service_request_id) ?? [];
    serviceEventsByRequest.set(event.service_request_id, [...existing, event]);
  }
  const { data: serviceDeliveries, error: serviceDeliveriesError } = serviceRequestIds.length
    ? await supabase.from("service_request_deliveries")
        .select("id,service_request_id,completed_by,summary,completion_reason,completed_at")
        .in("service_request_id", serviceRequestIds)
    : { data: [], error: null };
  const deliveryByServiceRequest = new Map((serviceDeliveries ?? []).map((delivery) => [delivery.service_request_id, delivery]));
  return <main className="dashboard-main admin-workspace"><div className="dashboard-content">
    <AdminAnalytics />
    {adminDataError ? <div className="notice" role="alert">Alguns indicadores do centro de controlo não puderam ser carregados. Os valores afectados são ocultados em vez de apresentados como zero.</div> : null}
    <section className="admin-control-center" aria-label="Resumo operacional">
      <div className="admin-control-heading">
        <div><span className="dashboard-kicker">Centro de controlo</span><h2>O que precisa de atenção</h2><p>Indicadores operacionais para orientar a próxima acção.</p></div>
      </div>
      <div className="admin-control-stats">
        <a className="admin-control-stat admin-control-stat-priority" href="#pedidos-servico">
          <span className="admin-control-stat-label">Pedidos por tratar</span><strong>{adminDataError ? "—" : (newRequests ?? 0) + (reviewRequests ?? 0)}</strong><span>{adminDataError ? "Indicador indisponível" : (newRequests ?? 0) + " recebidos · " + (reviewRequests ?? 0) + " em análise"}</span><b>Rever pedidos <span aria-hidden="true">→</span></b>
        </a>
        <a className="admin-control-stat" href="#pedidos-servico">
          <span className="admin-control-stat-label">Pedidos aceites</span><strong>{adminDataError ? "—" : acceptedRequests ?? 0}</strong><span>Pedidos aceites e ainda não concluídos</span><b>Acompanhar pedidos <span aria-hidden="true">→</span></b>
        </a>
        <a className="admin-control-stat" href="#ofertas">
          <span className="admin-control-stat-label">Ofertas em rascunho</span><strong>{adminDataError ? "—" : draftListings ?? 0}</strong><span>Ofertas que ainda precisam de revisão antes da publicação</span><b>Rever ofertas <span aria-hidden="true">→</span></b>
        </a>
        <a className="admin-control-stat" href="/dashboard/admin?responsavel=mine#pedidos-servico">
          <span className="admin-control-stat-label">Atribuídos a mim</span><strong>{adminDataError ? "—" : myAssignedRequests ?? 0}</strong><span>Pedidos activos sob responsabilidade directa.</span><b>Abrir a minha fila <span aria-hidden="true">→</span></b>
        </a>
        <a className="admin-control-stat" href="/dashboard/admin?responsavel=unassigned#pedidos-servico">
          <span className="admin-control-stat-label">Pedidos por atribuir</span><strong>{adminDataError ? "—" : unassignedRequests ?? 0}</strong><span>Pedidos activos sem responsável definido.</span><b>Atribuir pedidos <span aria-hidden="true">→</span></b>
        </a>
        <a className="admin-control-stat" href="#pedidos-servico">
          <span className="admin-control-stat-label">Pedidos em execução</span><strong>{adminDataError ? "—" : inProgressRequests ?? 0}</strong><span>Pedidos com trabalho operacional iniciado</span><b>Acompanhar pedidos <span aria-hidden="true">→</span></b>
        </a>
      </div>

    </section>

    <section className="dashboard-section admin-alert-center" aria-label="Alertas operacionais">
      <div className="dashboard-section-head"><div><span className="dashboard-kicker">Atenção preventiva</span><h2>Alertas que exigem acompanhamento</h2><p>Os alertas são calculados a partir dos prazos e estados registados. Pedidos sem actualização há mais de 7 dias são destacados para revisão.</p></div></div>
      <div className="admin-alert-grid">
        <a className="admin-alert-card admin-alert-critical" href="/dashboard/admin/oportunidades?prazo=expirado">
          <span className="admin-alert-topline"><span>Oportunidades expiradas</span><span className="admin-alert-mark">Prazo</span></span>
          <strong>{adminDataError ? "—" : expiredOpportunities ?? 0}</strong><span>Publicadas com data de encerramento anterior a hoje.</span><b>Ver oportunidades <span aria-hidden="true">→</span></b>
        </a>
        <a className="admin-alert-card" href="/dashboard/admin/publicidade?alerta=pendentes">
          <span className="admin-alert-topline"><span>Campanhas por analisar</span><span className="admin-alert-mark">Decisão</span></span>
          <strong>{adminDataError ? "—" : (pendingBusinessCampaigns ?? 0) + (pendingPartnerCampaigns ?? 0)}</strong><span>{adminDataError ? "Indicador indisponível" : (pendingBusinessCampaigns ?? 0) + " empresariais pendentes · " + (pendingPartnerCampaigns ?? 0) + " de parceiros solicitadas."}</span><b>Rever campanhas <span aria-hidden="true">→</span></b>
        </a>
        <a className="admin-alert-card admin-alert-critical" href="/dashboard/admin/publicidade?alerta=expiradas">
          <span className="admin-alert-topline"><span>Campanhas activas fora do prazo</span><span className="admin-alert-mark">Prazo</span></span>
          <strong>{adminDataError ? "—" : (expiredBusinessCampaigns ?? 0) + (expiredPartnerCampaigns ?? 0)}</strong><span>Campanhas ainda marcadas como activas, mas com data final ultrapassada.</span><b>Ver campanhas <span aria-hidden="true">→</span></b>
        </a>
        <a className="admin-alert-card" href="/dashboard/admin?alerta=sem-actualizacao#pedidos-servico">
          <span className="admin-alert-topline"><span>Pedidos sem actualização</span><span className="admin-alert-mark">7+ dias</span></span>
          <strong>{adminDataError ? "—" : staleServiceRequests ?? 0}</strong><span>Pedidos não concluídos nem cancelados, sem actualização há mais de 7 dias.</span><b>Rever pedidos <span aria-hidden="true">→</span></b>
        </a>
        <a className="admin-alert-card admin-alert-critical" href="/dashboard/admin?alerta=orcamentos-expirados#pedidos-servico">
          <span className="admin-alert-topline"><span>Propostas expiradas</span><span className="admin-alert-mark">Prazo</span></span>
          <strong>{adminDataError ? "—" : expiredQuotes ?? 0}</strong><span>Orçamentos cujo prazo de aceitação já terminou.</span><b>Rever propostas <span aria-hidden="true">→</span></b>
        </a>
        <a className="admin-alert-card" href="/dashboard/admin/notificacoes-falhadas">
          <span className="admin-alert-topline"><span>Falhas de notificações</span><span className="admin-alert-mark">Auditoria</span></span>
          <strong>Rever</strong><span>Consulte falhas registadas na entrega de notificações internas e documente o tratamento.</span><b>Abrir registo de falhas <span aria-hidden="true">→</span></b>
        </a>
      </div>
    </section>

    {result ? <div className="notice admin-result-notice" role={result === "error" ? "alert" : "status"}>
      {result === "success"
        ? action === "business" ? "Visibilidade da empresa actualizada." : action === "listing" ? "Estado da oferta actualizado." : "Pedido de serviço actualizado."
        : action === "business" ? "Não foi possível actualizar a empresa. Verifique os dados e as permissões." : action === "listing" ? "Não foi possível actualizar a oferta. Verifique os dados e as permissões." : "Não foi possível actualizar o pedido. Verifique os dados e as permissões."}
    </div> : null}

    <section className="dashboard-section admin-request-section" id="pedidos-servico">
      {staleOnly ? <p className="notice admin-filter-notice">Filtro activo: pedidos não concluídos nem cancelados, sem actualização há mais de 7 dias. <a href="/dashboard/admin#pedidos-servico">Ver todos os pedidos</a></p> : null}
      {expiredQuotesOnly ? <p className="notice admin-filter-notice">Filtro activo: propostas cujo prazo de aceitação terminou. <a href="/dashboard/admin#pedidos-servico">Ver todos os pedidos</a></p> : null}
      <div className="dashboard-section-head">
        <div><span className="dashboard-kicker">Operação prioritária</span><h2>Pedidos de serviços MozEmpresas</h2><p>Acompanhe os pedidos recebidos e actualize o estado operacional.</p></div>
        <span className="directory-results-summary"><strong>{requestTotal === null ? "—" : requestTotal.toLocaleString("pt-MZ")}</strong><span>pedidos encontrados</span></span>
      </div>

      <form method="get" className="admin-request-form" aria-label="Filtrar pedidos de serviço">
        {staleOnly ? <input type="hidden" name="alerta" value="sem-actualizacao" /> : null}
        <Field label="Responsável" htmlFor="admin-service-assignee-filter">
          <Select id="admin-service-assignee-filter" name="responsavel" defaultValue={selectedAssignee}>
            <option value="ALL">Todos os responsáveis</option>
            <option value="mine">Atribuídos a mim</option>
            <option value="unassigned">Por atribuir</option>
          </Select>
        </Field>
        <Field label="Estado do pedido" htmlFor="admin-service-status-filter">
          <Select id="admin-service-status-filter" name="estado" defaultValue={selectedStatus}>
            <option value="ALL">Todos os estados</option>
            {statuses.map(([value, label]) => <option value={value} key={value}>{label}</option>)}
          </Select>
        </Field>
        <Button variant="secondary" type="submit">Filtrar pedidos</Button>
        <a className="btn" href={staleOnly ? "/dashboard/admin?alerta=sem-actualizacao#pedidos-servico" : "/dashboard/admin#pedidos-servico"}>Limpar filtro</a>
      </form>
      <div className="admin-request-list">
        {requestsResult.error ? <div className="admin-request-empty" role="alert"><strong>Não foi possível carregar os pedidos.</strong><span>O painel não apresenta um estado vazio quando a consulta falha.</span></div> : prioritizedRequests.length ? prioritizedRequests.map((request) => {
          const service = Array.isArray(request.platform_services) ? request.platform_services[0] : request.platform_services;
          const business = Array.isArray(request.businesses) ? request.businesses[0] : request.businesses;
          return <article className="admin-request-card" key={request.id}>
            <div className="admin-request-head">
              <div><span className="dashboard-kicker">{service?.name || "Serviço MozEmpresas"}</span><h3>{business?.name || "Pedido individual"}</h3><small>{new Date(request.created_at).toLocaleString("pt-MZ")}</small></div>
              <span className="tag">{statusLabel.get(request.status as typeof statuses[number][0]) || codeLabel(request.status)}</span>
            </div>
            <div className="admin-request-meta">
              <span>Valor proposto: <strong>{request.fee_exempt ? "Sem custo (empresa isenta)" : request.requested_price != null ? `${request.currency || "MZN"} ${Number(request.requested_price).toLocaleString("pt-MZ")}` : "Por definir"}</strong></span>
              {request.quote_expires_at ? <span>Validade da proposta: <strong>{new Date(request.quote_expires_at).toLocaleString("pt-MZ", { dateStyle: "medium", timeStyle: "short", timeZone: "Africa/Maputo" })}{new Date(request.quote_expires_at).getTime() <= now.getTime() ? " · Expirada" : ""}</strong></span> : request.status === "QUOTED" ? <span>Validade da proposta: <strong>Sem prazo definido</strong></span> : null}
              <span>Última actualização: {new Date(request.updated_at || request.created_at).toLocaleDateString("pt-MZ")}</span>
              <span>Responsável: <strong>{request.assigned_to ? staffNames.get(request.assigned_to) || "Responsável atribuído" : "Por atribuir"}</strong></span>
            </div>
            <p>{request.notes || "Sem observações adicionais."}</p>
            {serviceDeliveriesError ? (
              <p className="notice" role="alert">O registo da entrega não está disponível. Não é possível confirmar os detalhes da conclusão neste momento.</p>
            ) : deliveryByServiceRequest.has(request.id) ? (() => {
              const delivery = deliveryByServiceRequest.get(request.id)!;
              return <details className="service-request-delivery" open>
                <summary>Entrega registada · {new Date(delivery.completed_at).toLocaleString("pt-MZ", { dateStyle: "medium", timeStyle: "short", timeZone: "Africa/Maputo" })}</summary>
                <p><strong>Resumo da entrega</strong></p>
                <p>{delivery.summary}</p>
                <p><strong>Justificação do fecho:</strong> {delivery.completion_reason}</p>
                <small>Responsável: {staffNames.get(delivery.completed_by) || "Membro da equipa"}</small>
              </details>;
            })() : request.status === "COMPLETED" ? (
              <p className="notice" role="alert">O pedido está marcado como concluído, mas não foi encontrado um registo de entrega associado. Requer reconciliação operacional.</p>
            ) : null}
            {serviceAdminEventsError ? <p className="notice" role="alert">O histórico administrativo deste pedido não está disponível.</p> : <details><summary>Histórico de decisões · {(serviceEventsByRequest.get(request.id) ?? []).length} evento(s)</summary>{(serviceEventsByRequest.get(request.id) ?? []).map((event) => <p key={event.id}>{event.event_type === "STATUS_CHANGED" ? `${event.old_status} → ${event.new_status}` : event.event_type === "ASSIGNEE_CHANGED" ? `Responsável: ${event.old_assigned_to ? staffNames.get(event.old_assigned_to) || "Anterior" : "Sem responsável"} → ${event.new_assigned_to ? staffNames.get(event.new_assigned_to) || "Novo responsável" : "Sem responsável"}` : `Orçamento actualizado${event.old_requested_price !== event.new_requested_price ? ` · ${event.old_requested_price ?? "—"} → ${event.new_requested_price ?? "—"} MZN` : ""}${event.old_quote_expires_at !== event.new_quote_expires_at ? ` · validade ${event.old_quote_expires_at ? new Date(event.old_quote_expires_at).toLocaleString("pt-MZ", { timeZone: "Africa/Maputo" }) : "sem prazo"} → ${event.new_quote_expires_at ? new Date(event.new_quote_expires_at).toLocaleString("pt-MZ", { timeZone: "Africa/Maputo" }) : "sem prazo"}` : ""}`} · {new Date(event.created_at).toLocaleString("pt-MZ")}<br />Motivo: {event.action_reason}</p>)}</details>}
            <form action={async (formData) => { "use server"; const outcome = await updatePlatformServiceRequest(formData); redirect(`/dashboard/admin?result=${"error" in outcome ? "error" : "success"}&action=service`); }} className="admin-request-form">
              <input type="hidden" name="requestId" value={request.id} />
              <Field label="Estado" htmlFor={`request-status-${request.id}`}>
                <Select id={`request-status-${request.id}`} name="status" defaultValue={request.status}>{statuses.filter(([value]) => value === request.status || ((adminServiceTransitions[request.status] ?? []).includes(value) && (value !== "IN_PROGRESS" || request.assigned_to === user?.id) && (value !== "COMPLETED" || request.assigned_to === user?.id))).map(([value,label]) => <option value={value} key={value}>{label}</option>)}</Select>
              </Field>
              <Field label="Valor proposto" htmlFor={`request-price-${request.id}`} hint="Deixe em branco se ainda não houver orçamento.">
                <Input id={`request-price-${request.id}`} name="requestedPrice" type="number" min="0" step="0.01" defaultValue={request.requested_price ?? ""} placeholder="Por definir" />
              </Field>
              <Field label="Prazo de aceitação da proposta" htmlFor={`request-expiry-${request.id}`} hint="Opcional. Sem data, a proposta não expira automaticamente. A data é definida pela ALINVEST.">
                <Input id={`request-expiry-${request.id}`} name="quoteExpiresAt" type="datetime-local" defaultValue={request.quote_expires_at ? new Date(request.quote_expires_at).toLocaleString("sv-SE", { timeZone: "Africa/Maputo" }).replace(" ", "T").slice(0,16) : ""} />
              </Field>
              {request.status === "IN_PROGRESS" ? (
                <Field label="Resumo da entrega (obrigatório para concluir)" htmlFor={`request-completion-${request.id}`}>
                  <textarea id={`request-completion-${request.id}`} name="completionSummary" minLength={30} maxLength={5000} rows={4} placeholder="Descreva o trabalho realizado, os resultados entregues e eventuais recomendações." className="form-textarea" />
                </Field>
              ) : null}
              <Field label="Justificação obrigatória (mín. 8 caracteres)" htmlFor={`request-reason-${request.id}`}><Input id={`request-reason-${request.id}`} name="reason" required minLength={8} maxLength={500} placeholder="Motivo da decisão ou alteração do orçamento" /></Field>
              <p className="muted wide">A descrição enviada pelo solicitante é preservada durante as actualizações de estado e orçamento.</p>
              <Button variant="primary" type="submit">Actualizar pedido</Button>
            </form>
            {platformStaffError ? <p className="notice" role="alert">A lista de responsáveis não está disponível; a atribuição foi desactivada.</p> : (
              <form action={assignPlatformServiceRequest} className="admin-request-form">
                <input type="hidden" name="requestId" value={request.id} />
                <Field label="Responsável interno" htmlFor={`request-assignee-${request.id}`}>
                  <Select id={`request-assignee-${request.id}`} name="assigneeId" defaultValue={request.assigned_to ?? ""}>
                    <option value="">Sem responsável</option>
                    {platformStaffRows.filter((staff) => staff.active && staff.role === "super_admin").map((staff) => (
                      <option value={staff.user_id} key={staff.user_id}>{staff.full_name}</option>
                    ))}
                  </Select>
                </Field>
                <Field label="Justificação da atribuição (mín. 8 caracteres)" htmlFor={`request-assignment-reason-${request.id}`}>
                  <Input id={`request-assignment-reason-${request.id}`} name="assignmentReason" required minLength={8} maxLength={500} placeholder="Motivo da atribuição ou remoção" />
                </Field>
                <Button variant="secondary" type="submit">Guardar responsável</Button>
              </form>
            )}
          </article>;
        }) : <div className="admin-request-empty"><strong>Nenhum pedido de serviço recebido.</strong><span>Quando uma empresa solicitar um add-on, o pedido aparecerá aqui.</span></div>}
      </div>
      {requestTotal !== null && requestTotal > requestPageSize ? <nav className="admin-request-form" aria-label="Paginação de pedidos de serviço">
        <span className="muted">Página {requestPage} de {requestPageCount} · {requestTotal.toLocaleString("pt-MZ")} pedidos</span>
        {requestPage > 1 ? <a className="btn" href={requestPageHref(requestPage - 1)}>Anterior</a> : null}
        {requestPage < requestPageCount ? <a className="btn primary" href={requestPageHref(requestPage + 1)}>Seguinte</a> : null}
      </nav> : null}
    </section>

  </div></main>;
}
