export const dynamic = "force-dynamic";

import { loadPriceSurcharge, withSurcharge } from "@/lib/finance/surcharge";
import { redirect } from "next/navigation";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { PlatformServicesCatalog } from "@/components/platform-services-catalog";
import { PlatformServiceRequestActions } from "@/components/platform-service-request-actions";
import { getManagedBusinessIds } from "@/lib/businesses/permissions";

function orderStatus(status: string) {
  const map: Record<string, string> = {
    PENDING_PAYMENT: "Pagamento pendente",
    PAID: "Activo",
    IN_PROGRESS: "Em execução",
    COMPLETED: "Concluído",
    CANCELLED: "Cancelado",
    FAILED: "Falhou",
  };
  return map[status] || status;
}

function termLabel(order: { starts_at: string | null; ends_at: string | null; renewal_period: string | null }) {
  if (!order.ends_at) return "Prazo a definir";
  const end = new Date(order.ends_at).toLocaleDateString("pt-MZ");
  if (order.renewal_period === "MONTHLY") return "Mensal · até " + end;
  if (order.renewal_period === "ANNUAL") return "Anual · até " + end;
  return "Até " + end;
}

export default async function ServicesPage({
  searchParams,
}: {
  searchParams: Promise<{ pedidosPagina?: string; contratacoesPagina?: string }>;
}) {
  const params = await searchParams;
  const requestPageSize = 10;
  const orderPageSize = 10;
  const requestPage = Math.max(1, Math.min(10000, Number.parseInt(params.pedidosPagina ?? "1", 10) || 1));
  const orderPage = Math.max(1, Math.min(10000, Number.parseInt(params.contratacoesPagina ?? "1", 10) || 1));
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const managedBusinessIds = await getManagedBusinessIds(supabase, user.id);
  let ordersQuery = supabase
    .from("platform_service_orders")
    .select("id,service_id,business_id,status,amount_mzn,currency,starts_at,ends_at,renewal_period,auto_renew,created_at", { count: "exact" })
    .order("created_at", { ascending: false });
  if (managedBusinessIds.length) ordersQuery = ordersQuery.in("business_id", managedBusinessIds);
  else ordersQuery = ordersQuery.eq("business_id", "00000000-0000-4000-8000-000000000000");

  let requestsQuery = supabase
    .from("service_requests")
    .select("id,service_id,requester_user_id,requester_business_id,status,requested_price,quote_expires_at,currency,notes,fee_exempt,assigned_to,assigned_at,created_at,updated_at", { count: "exact" })
    .order("created_at", { ascending: false });
  if (managedBusinessIds.length) {
    requestsQuery = requestsQuery.or(`requester_user_id.eq.${user.id},requester_business_id.in.(${managedBusinessIds.join(",")})`);
  } else {
    requestsQuery = requestsQuery.eq("requester_user_id", user.id);
  }

  const [{ data: serviceRows, error: serviceRowsError }, ordersResult, requestsResult] = await Promise.all([
    supabase
      .from("platform_services")
      .select("id,slug,name,description,category,price,currency,billing,default_term_days")
      .eq("active", true)
      .order("category")
      .order("name"),
    ordersQuery.range((orderPage - 1) * orderPageSize, orderPage * orderPageSize - 1),
    requestsQuery.range((requestPage - 1) * requestPageSize, requestPage * requestPageSize - 1),
  ]);
  const orders = ordersResult.data;
  const serviceRequests = requestsResult.data;
  const ordersTotal = ordersResult.count ?? 0;
  const requestsTotal = requestsResult.count ?? 0;
  const ordersPageCount = Math.max(1, Math.ceil(ordersTotal / orderPageSize));
  const requestsPageCount = Math.max(1, Math.ceil(requestsTotal / requestPageSize));

  const requestIds = (serviceRequests ?? []).map(request => request.id);
  const { data: requestEvents, error: requestEventsError } = requestIds.length
    ? await supabase.from("service_request_status_events")
        .select("id,service_request_id,from_status,to_status,created_at")
        .in("service_request_id", requestIds)
        .order("created_at", { ascending: true })
    : { data: [] as { id: string; service_request_id: string; from_status: string | null; to_status: string; created_at: string }[] };
  const { data: requestDeliveries, error: requestDeliveriesError } = requestIds.length
    ? await supabase.from("service_request_deliveries")
        .select("id,service_request_id,summary,completed_at")
        .in("service_request_id", requestIds)
        .order("completed_at", { ascending: false })
    : { data: [] as { id: string; service_request_id: string; summary: string; completed_at: string }[] };
  const deliveryByRequest = new Map((requestDeliveries ?? []).map(delivery => [delivery.service_request_id, delivery]));
  const requestEventsById = new Map<string, typeof requestEvents>();
  for (const event of requestEvents ?? []) {
    const current = requestEventsById.get(event.service_request_id) ?? [];
    current.push(event);
    requestEventsById.set(event.service_request_id, current);
  }

  const orderIds = (orders ?? []).map(order => order.id);
  const { data: adjustments, error: adjustmentsError } = orderIds.length
    ? await supabase.from("platform_service_adjustments")
        .select("order_id,adjustment_type,amount_mzn,credits,currency,external_refund_reference,reason,created_at")
        .in("order_id", orderIds)
    : { data: [] as { order_id: string; adjustment_type: string; amount_mzn: number; credits: number; currency: string; external_refund_reference: string | null; reason: string; created_at: string }[] };
  const adjustmentByOrder = new Map((adjustments ?? []).map(item => [item.order_id, item]));

  const { data: subscriptions, error: subscriptionsError } = managedBusinessIds.length
    ? await supabase.from("platform_service_subscriptions")
        .select("id,service_id,business_id,status,ends_at,renewal_period,platform_services(name,slug,active),businesses(name)")
        .in("business_id", managedBusinessIds).in("status", ["ACTIVE", "EXPIRED"]).order("ends_at", { ascending: false }).limit(50)
    : { data: [], error: null };
  const one = <T,>(value: T | T[] | null) => Array.isArray(value) ? value[0] ?? null : value;
  const now = new Date().getTime();
  // The latest period of each service: an old one already followed by another needs no action.
  const recurring = [...new Map([...(subscriptions ?? [])].reverse().map((item) => [item.business_id + item.service_id, item])).values()].reverse();

  const surcharge = await loadPriceSurcharge(supabase);
  const services = (serviceRows ?? []).map((service) => ({ ...service, price: service.price == null ? null : withSurcharge(service.price, surcharge) }));
  const serviceNames = new Map(services.map((service) => [service.id, service.name]));
  const categories = [...new Set(services.map((service) => service.category))];
  const requestStatusLabels: Record<string, string> = {
    REQUESTED: "Pedido recebido",
    UNDER_REVIEW: "Em análise",
    QUOTED: "Proposta enviada",
    ACCEPTED: "Aceite",
    IN_PROGRESS: "Em execução",
    COMPLETED: "Concluído",
    CANCELLED: "Cancelado",
  };

  return (
    <main className="dashboard-main">
      <div className="dashboard-content">
        <header className="dashboard-topbar services-page-hero">
          <div>
            <span className="dashboard-kicker">Gestão · {services.length} {services.length === 1 ? "serviço" : "serviços"}</span>
            <h1>Serviços</h1>
            <p>
              Contrate apoio da própria plataforma para operações específicas. Cada serviço apresenta
              claramente o seu prazo ou período de contratação; os serviços recorrentes podem ser renovados.
            </p>
          </div>
          <div className="page-summary">
            <strong>{categories.length}</strong>
            <span>{categories.length === 1 ? "área de apoio" : "áreas de apoio"}</span>
          </div>
        </header>

        <div className="services-catalog-surface"><div className="responsive-next-step"><span className="dashboard-kicker">Próxima acção</span><strong>Escolha o apoio que precisa de executar agora.</strong><span>O acompanhamento das contratações fica logo abaixo.</span></div>{serviceRowsError ? <p className="notice" role="alert">Não foi possível carregar o catálogo de serviços. Tente novamente mais tarde.</p> : <PlatformServicesCatalog services={services} />}</div>

        <section className="dashboard-section service-orders" id="pedidos-personalizados">
          <div className="dashboard-section-head">
            <div>
              <span className="dashboard-kicker">Pedidos personalizados</span>
              <h2>Pedidos em análise</h2>
              <p>Acompanhe os serviços que exigem avaliação de escopo ou proposta antes da contratação.</p>
            </div>
          </div>
          {requestsResult.error ? (
            <p className="notice" role="alert">Não foi possível carregar os seus pedidos personalizados. O histórico não foi apresentado como vazio.</p>
          ) : serviceRequests?.length ? (
            <div className="service-order-list">
              {serviceRequests.map((request) => (
                <article className="service-order-row" key={request.id}>
                  <div>
                    <strong>{serviceNames.get(request.service_id) || "Serviço MozEmpresas"}</strong>
                    <small>Pedido de {new Date(request.created_at).toLocaleDateString("pt-MZ")}</small>
                    {request.notes ? <p>{request.notes}</p> : null}
                    <div className="service-request-assignment">
                      <strong>Responsabilidade operacional</strong>
                      <small>{request.assigned_to ? "O pedido foi atribuído a um responsável da equipa MozEmpresas." : "O pedido aguarda atribuição a um responsável da equipa MozEmpresas."}</small>
                      {request.assigned_at ? <small>Atribuição registada em {new Date(request.assigned_at).toLocaleString("pt-MZ", { dateStyle: "medium", timeStyle: "short", timeZone: "Africa/Maputo" })}</small> : null}
                    </div>
                    {request.fee_exempt ? <small>Sem custo para a sua empresa</small> : request.requested_price != null ? <small>Proposta: {Number(request.requested_price).toLocaleString("pt-MZ")} {request.currency || "MZN"}</small> : null}
                    {request.status === "QUOTED" && request.quote_expires_at ? <small>Válida até {new Date(request.quote_expires_at).toLocaleString("pt-MZ", { dateStyle: "medium", timeStyle: "short", timeZone: "Africa/Maputo" })}</small> : null}
                    {request.status === "QUOTED" && request.quote_expires_at && new Date(request.quote_expires_at).getTime() <= Date.now() ? <p className="notice" role="status">O prazo desta proposta terminou. Solicite à equipa uma nova proposta para continuar.</p> : null}
                    {(requestEventsById.get(request.id) ?? []).length ? (
                      <div className="service-request-history" aria-label="Histórico do pedido">
                        <small><strong>Histórico</strong></small>
                        {(requestEventsById.get(request.id) ?? []).map(event => (
                          <small key={event.id}>
                            {event.from_status ? requestStatusLabels[event.from_status] || event.from_status : "Pedido criado"}
                            {" → "}{requestStatusLabels[event.to_status] || event.to_status}
                            {" · "}{new Date(event.created_at).toLocaleString("pt-MZ", { dateStyle: "short", timeStyle: "short", timeZone: "Africa/Maputo" })}
                          </small>
                        ))}
                      </div>
                    ) : null}
                    {deliveryByRequest.has(request.id) ? (
                      <div className="service-request-delivery">
                        <strong>Entrega registada</strong>
                        <p>{deliveryByRequest.get(request.id)?.summary}</p>
                        <small>Concluído em {new Date(deliveryByRequest.get(request.id)!.completed_at).toLocaleString("pt-MZ", { dateStyle: "short", timeStyle: "short", timeZone: "Africa/Maputo" })}</small>
                      </div>
                    ) : null}
                    {request.requester_user_id === user.id && ["REQUESTED", "UNDER_REVIEW", "QUOTED", "ACCEPTED"].includes(request.status) ? (
                      <PlatformServiceRequestActions requestId={request.id} status={request.status} quotedPrice={request.requested_price} quoteExpiresAt={request.quote_expires_at} />
                    ) : null}
                  </div>
                  <div className="service-order-meta">
                    <span className={request.status === "COMPLETED" ? "active" : ""}>{requestStatusLabels[request.status] || request.status}</span>
                    <small>Actualizado: {new Date(request.updated_at || request.created_at).toLocaleDateString("pt-MZ")}</small>
                  </div>
                </article>
              ))}
            </div>
          ) : (
            <p className="muted">Ainda não submeteu pedidos personalizados de serviço.</p>
          )}
          {requestEventsError && serviceRequests?.length ? <p className="notice" role="alert">O histórico de estados de alguns pedidos não está disponível neste momento.</p> : null}
          {requestDeliveriesError && serviceRequests?.length ? <p className="notice" role="alert">Os comprovativos de entrega não estão disponíveis neste momento.</p> : null}
          {requestsTotal > requestPageSize ? (
            <nav className="admin-request-form" aria-label="Paginação de pedidos personalizados">
              <span className="muted">Página {requestPage} de {requestsPageCount} · {requestsTotal.toLocaleString("pt-MZ")} pedidos</span>
              {requestPage > 1 ? <Link className="btn" href={`/dashboard/servicos?pedidosPagina=${requestPage - 1}#pedidos-personalizados`}>Anterior</Link> : null}
              {requestPage < requestsPageCount ? <Link className="btn primary" href={`/dashboard/servicos?pedidosPagina=${requestPage + 1}#pedidos-personalizados`}>Seguinte</Link> : null}
            </nav>
          ) : null}
        </section>

        {subscriptionsError ? <p className="notice" role="alert">Não foi possível carregar as renovações. Actualize a página.</p> : recurring.length ? (
          <section className="dashboard-section" id="renovacoes">
            <div className="dashboard-section-head"><div><span className="dashboard-kicker">Renovações</span><h2>Serviços mensais e anuais</h2><p>Avisamos 7 dias e 1 dia antes do fim. Ao renovar antes, o novo período soma-se ao que ainda falta.</p></div></div>
            {recurring.map((item) => {
              const service = one(item.platform_services);
              const ended = item.status === "EXPIRED" || new Date(item.ends_at).getTime() <= now;
              const soon = !ended && new Date(item.ends_at).getTime() - now <= 7 * 86_400_000;
              return <article className="record" key={item.id}><div className="record-head"><div><strong>{service?.name ?? "Serviço MozEmpresas"}</strong><small>{one(item.businesses)?.name ?? "Empresa"} · {item.renewal_period === "ANNUAL" ? "Anual" : "Mensal"}</small></div>
                <span className="status-pill" data-tone={ended ? "danger" : soon ? "warning" : "success"}>{ended ? "Terminou em" : "Activo até"} {new Date(item.ends_at).toLocaleDateString("pt-MZ", { timeZone: "Africa/Maputo" })}</span></div>
                {service?.active ? <div className="record-links"><Link className={soon || ended ? "btn primary" : "btn"} href={`/dashboard/servicos/${service.slug}?empresa=${item.business_id}#contratar`}>{ended ? "Contratar de novo" : "Renovar"}</Link></div> : <p className="muted">Este serviço já não está à venda.</p>}</article>;
            })}
          </section>
        ) : null}

        <section className="dashboard-section service-orders" id="servicos-contratados">
          <div className="dashboard-section-head">
            <div>
              <span className="dashboard-kicker">Acompanhamento</span>
              <h2>Serviços contratados</h2>
              <p>Consulte prazos, estado e recorrência dos serviços adquiridos pelas suas empresas.</p>
            </div>
          </div>

          {ordersResult.error ? (
            <p className="notice" role="alert">Não foi possível carregar as contratações da sua empresa. Tente novamente mais tarde.</p>
          ) : orders?.length ? (
            <div className="service-order-list">
              {orders.map((order) => {
                const serviceName = serviceNames.get(order.service_id) || "Serviço MozEmpresas";
                return (
                  <div className="service-order-row" key={order.id}>
                    <div>
                      <strong>{serviceName}</strong>
                      <small>{termLabel(order)} · {new Date(order.created_at).toLocaleDateString("pt-MZ")}</small>
                    </div>
                    <div className="service-order-meta">
                      <span className={order.status === "PAID" || order.status === "IN_PROGRESS" ? "active" : ""}>
                        {order.auto_renew ? "Recorrência activa" : orderStatus(order.status)}
                      </span>
                      <strong>{Number(order.amount_mzn).toLocaleString("pt-MZ")} {order.currency || "MZN"}</strong>
                    </div>
                    {adjustmentByOrder.has(order.id) ? (() => {
                      const adjustment = adjustmentByOrder.get(order.id)!;
                      return <div className="service-order-adjustment">
                        <strong>{adjustment.adjustment_type === "CREDIT_REFUND" ? "Créditos devolvidos" : adjustment.adjustment_type === "MPESA_REFUND" ? "Reembolso M-Pesa registado" : "Pagamento pendente cancelado"}</strong>
                        <small>{adjustment.credits > 0 ? adjustment.credits + " créditos" : Number(adjustment.amount_mzn).toLocaleString("pt-MZ") + " " + (adjustment.currency || "MZN")} · {new Date(adjustment.created_at).toLocaleDateString("pt-MZ")}</small>
                        {adjustment.external_refund_reference ? <small>Referência do reembolso: {adjustment.external_refund_reference}</small> : null}
                        <small>Motivo: {adjustment.reason}</small>
                      </div>;
                    })() : null}
                  </div>
                );
              })}
            </div>
          ) : (
            <p className="muted">Ainda não tem serviços contratados. Explore as opções acima para começar.</p>
          )}
          {adjustmentsError && orders?.length ? <p className="notice" role="alert">O histórico de ajustamentos e reembolsos não está disponível neste momento.</p> : null}
          {ordersTotal > orderPageSize ? (
            <nav className="admin-request-form" aria-label="Paginação de serviços contratados">
              <span className="muted">Página {orderPage} de {ordersPageCount} · {ordersTotal.toLocaleString("pt-MZ")} contratações</span>
              {orderPage > 1 ? <Link className="btn" href={`/dashboard/servicos?contratacoesPagina=${orderPage - 1}#servicos-contratados`}>Anterior</Link> : null}
              {orderPage < ordersPageCount ? <Link className="btn primary" href={`/dashboard/servicos?contratacoesPagina=${orderPage + 1}#servicos-contratados`}>Seguinte</Link> : null}
            </nav>
          ) : null}
        </section>
      </div>
    </main>
  );
}
