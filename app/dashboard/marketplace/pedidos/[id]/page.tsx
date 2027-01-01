import { codeLabel } from "@/lib/ui/labels";
export const dynamic = "force-dynamic";

import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { submitBusinessReview } from "@/lib/reviews/actions";
import operations from "@/components/operations.module.css";
import { canManageBusiness, getManagedBusinessIds } from "@/lib/businesses/permissions";

const orderStatusLabels: Record<string, string> = {
  INTERESTED: "Interesse recebido",
  CONTACTED: "Contactado",
  NEGOTIATING: "Em negociação",
  AGREED: "Acordado",
  COMPLETED: "Concluído",
  CANCELLED: "Encerrado",
};
const paymentLabels: Record<string, string> = {
  NOT_REQUIRED: "Sem pagamento na plataforma",
  PENDING: "Pendente",
  PROOF_SUBMITTED: "Comprovativo submetido",
  PAID: "Confirmado pelas partes",
  FAILED: "Falhou",
  REFUNDED: "Restituído",
};
const fulfillmentLabels: Record<string, string> = {
  NOT_STARTED: "Não iniciado",
  IN_PROGRESS: "Em execução",
  DELIVERED: "Entregue",
  COMPLETED: "Concluído",
  CANCELLED: "Cancelado",
};
const eventLabels: Record<string, string> = {
  STATUS_CHANGED: "Estado da negociação",
  PAYMENT_UPDATED: "Actualização de pagamento",
  FULFILLMENT_UPDATED: "Actualização da execução",
};

function dateLabel(value: string) {
  return new Date(value).toLocaleString("pt-MZ", {
    timeZone: "Africa/Maputo",
    dateStyle: "medium",
    timeStyle: "short",
  });
}

export default async function OrderTrackingPage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams?: Promise<{ avaliacao?: string }> }) {
  const { id } = await params;
  const reviewResult = searchParams ? (await searchParams).avaliacao : undefined;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login?next=/dashboard/marketplace");

  const managedBusinessIds = await getManagedBusinessIds(supabase, user.id);
  const { data: order, error: orderError } = await supabase.from("commerce_orders")
    .select("id,status,notes,created_at,payment_status,payment_reference,fulfillment_status,buyer_user_id,buyer_business_id")
    .eq("id", id).maybeSingle();
  if (orderError) return <main className="dashboard-main"><div className="dashboard-content"><p role="alert" className="notice">Não foi possível carregar o acompanhamento deste pedido. Actualize a página ou contacte o suporte.</p><Link href="/dashboard/marketplace?tab=comprar">Voltar ao marketplace</Link></div></main>;
  if (!order) notFound();

  const [{ data: items, error: itemsError }, { data: events, error: eventsError }] = await Promise.all([
    supabase.from("commerce_order_items").select("id,title,quantity,line_total,currency,seller_business_id").eq("order_id", id),
    supabase.from("commerce_order_events").select("id,event_type,from_status,to_status,note,created_at").eq("order_id", id).order("created_at", { ascending: false }).limit(100),
  ]);
  const isBuyer = order.buyer_user_id === user.id || Boolean(order.buyer_business_id && managedBusinessIds.includes(order.buyer_business_id));
  const sellerIdsForAccess = [...new Set((items ?? []).map((item) => item.seller_business_id).filter((value): value is string => Boolean(value)))];
  let isSeller = false;
  if (!itemsError) {
    for (const businessId of sellerIdsForAccess) {
      if (await canManageBusiness(supabase, user.id, businessId)) { isSeller = true; break; }
    }
  }
  if (!isBuyer && !isSeller) notFound();
  const returnHref = isSeller && !isBuyer ? "/dashboard/marketplace?tab=negociacoes" : "/dashboard/marketplace?tab=comprar";
  const returnLabel = isSeller && !isBuyer ? "← Voltar às negociações recebidas" : "← Voltar aos interesses de compra";
  const sellerIds = [...new Set((items ?? []).map((item) => item.seller_business_id).filter((value): value is string => Boolean(value)))];
  const { data: sellers, error: sellersError } = sellerIds.length
    ? await supabase.from("businesses").select("id,name").in("id", sellerIds)
    : { data: [], error: null };
  const sellerNames = new Map((sellers ?? []).map((seller) => [seller.id, seller.name]));
  const canReview = order.status === "COMPLETED" && order.buyer_user_id === user.id;
  const reviews = canReview ? await Promise.all((sellers ?? []).filter((seller) => !managedBusinessIds.includes(seller.id)).map(async (seller) => {
    const { data } = await supabase.rpc("get_my_business_review", { p_business_id: seller.id });
    const own = (data ?? [])[0] as { rating: number; body: string | null } | undefined;
    return { ...seller, own };
  })) : [];
  const dataUnavailable = Boolean(itemsError || eventsError || sellersError);

  return (
    <main className="dashboard-main">
      <div className="dashboard-content" style={{ maxWidth: 980 }}>
        <Link href={returnHref} className="text-link">{returnLabel}</Link>
        <header className="dashboard-topbar">
          <div className="dashboard-welcome">
            <span className="dashboard-kicker" style={{marginTop:8}}>Acompanhamento comercial</span>
            <h1>Pedido #{order.id.slice(0, 8)}</h1>
            <p>Consulte a evolução da negociação, as actualizações comunicadas pelas partes e o histórico do pedido.</p>
          </div>
          <aside className="page-summary">
            <span>Estado da negociação</span>
            <strong>{orderStatusLabels[order.status] || codeLabel(order.status)}</strong>
            <span>Criado em {dateLabel(order.created_at)}</span>
          </aside>
        </header>

        {dataUnavailable ? <p className="notice" role="alert">Parte do detalhe ou histórico não pôde ser carregada. Os dados em falta não são apresentados como inexistentes.</p> : null}

        <section className="business-form-card" style={{ marginTop: 18 }}>
          <div className="business-form-heading" style={{ marginTop: 0 }}>
            <span className="dashboard-kicker">Objecto do pedido</span>
            <h2>Produtos e serviços solicitados</h2>
          </div>
          {itemsError ? <p role="alert">Não foi possível carregar os itens deste pedido.</p> : (items ?? []).length ? <div style={{ display: "grid", gap: 12 }}>
            {(items ?? []).map((item) => <article key={item.id} style={{ borderTop: "1px solid #e5e7eb", paddingTop: 12 }}>
              <strong>{item.title}</strong>
              <p style={{ margin: "5px 0", color: "#68717c", fontSize: 13 }}>Quantidade: {item.quantity}{item.line_total != null ? " · Valor indicativo: " + Number(item.line_total).toLocaleString("pt-MZ") + " " + (item.currency || "MZN") : ""}</p>
              <small style={{ color: "#68717c" }}>Empresa vendedora: {sellerNames.get(item.seller_business_id || "") || "Empresa"}</small>
            </article>)}
          </div> : <p>Não existem itens disponíveis para apresentação.</p>}
          {order.notes ? <div style={{ marginTop: 14 }}><strong>Observações enviadas</strong><p style={{ whiteSpace: "pre-wrap" }}>{order.notes}</p></div> : null}
        </section>

        <section className="business-form-card" style={{ marginTop: 18 }}>
          <div className="business-form-heading" style={{ marginTop: 0 }}>
            <span className="dashboard-kicker">Execução fora da plataforma</span>
            <h2>Pagamento e execução</h2>
            <p>O MozEmpresas regista actualizações comunicadas pelas partes. A negociação, facturação, pagamento, entrega e execução decorrem directamente entre comprador e vendedor.</p>
          </div>
          <div style={{ display: "grid", gridTemplateColumns: "repeat(auto-fit,minmax(210px,1fr))", gap: 12 }}>
            <article style={{ padding: 16, border: "1px solid #e5e7eb", borderRadius: 12 }}>
              <small>Estado do pagamento</small>
              <strong style={{ display: "block", marginTop: 7 }}>{paymentLabels[order.payment_status || "NOT_REQUIRED"] || order.payment_status || "Sem indicação"}</strong>
              {order.payment_reference ? <small>Referência: {order.payment_reference}</small> : null}
            </article>
            <article style={{ padding: 16, border: "1px solid #e5e7eb", borderRadius: 12 }}>
              <small>Estado da execução</small>
              <strong style={{ display: "block", marginTop: 7 }}>{fulfillmentLabels[order.fulfillment_status || "NOT_STARTED"] || order.fulfillment_status || "Sem indicação"}</strong>
            </article>
          </div>
        </section>

        {reviewResult ? <p className={reviewResult === "registada" ? "account-success" : "form-error"} role={reviewResult === "registada" ? "status" : "alert"}>{reviewResult === "registada" ? "Avaliação registada. Obrigado." : reviewResult === "indisponivel" ? "Só pode avaliar depois de o vendedor concluir o pedido." : "Não foi possível registar a avaliação. Tente novamente."}</p> : null}
        {reviews.map((seller) => <section className="business-form-card" style={{ marginTop: 18 }} key={seller.id} aria-label={"Avaliar " + seller.name}>
          <div className="business-form-heading" style={{ marginTop: 0 }}>
            <span className="dashboard-kicker">Avaliação</span>
            <h2>{seller.own ? "A sua avaliação de " : "Avaliar "}{seller.name}</h2>
            <p>A classificação e o comentário ficam visíveis no perfil público da empresa, sem o seu nome.</p>
          </div>
          <form action={submitBusinessReview} className={operations.form}>
            <input type="hidden" name="order_id" value={order.id} /><input type="hidden" name="business_id" value={seller.id} />
            <label>Classificação<select name="rating" required defaultValue={seller.own?.rating ?? ""}><option value="" disabled>Escolher</option>{[5, 4, 3, 2, 1].map((value) => <option key={value} value={value}>{value} em 5</option>)}</select></label>
            <label className={operations.wide}>Comentário (opcional)<textarea name="body" maxLength={2000} defaultValue={seller.own?.body ?? ""} /></label>
            <div className={operations.actions}><button className="btn primary" type="submit">{seller.own ? "Actualizar avaliação" : "Publicar avaliação"}</button></div>
          </form>
        </section>)}

        <section className="business-form-card" style={{ marginTop: 18 }}>
          <div className="business-form-heading" style={{ marginTop: 0 }}>
            <span className="dashboard-kicker">Rastreabilidade</span>
            <h2>Histórico de actualizações</h2>
            <p>Registos cronológicos de alterações comunicadas pelas partes.</p>
          </div>
          {eventsError ? <p role="alert">Não foi possível carregar o histórico deste pedido.</p> : (events ?? []).length ? <ol style={{ display: "grid", gap: 14, paddingLeft: 20, margin: 0 }}>
            {(events ?? []).map((event) => <li key={event.id}>
              <strong>{eventLabels[event.event_type] || "Actualização do pedido"}</strong>
              {event.event_type === "STATUS_CHANGED" ? <p style={{ margin: "4px 0" }}>{orderStatusLabels[event.from_status || ""] || event.from_status || "Inicial"} → {orderStatusLabels[event.to_status] || event.to_status}</p> : event.event_type === "PAYMENT_UPDATED" ? <p style={{ margin: "4px 0" }}>{paymentLabels[event.from_status || ""] || event.from_status || "Inicial"} → {paymentLabels[event.to_status] || event.to_status}</p> : event.event_type === "FULFILLMENT_UPDATED" ? <p style={{ margin: "4px 0" }}>{fulfillmentLabels[event.from_status || ""] || event.from_status || "Inicial"} → {fulfillmentLabels[event.to_status] || event.to_status}</p> : null}
              {event.note ? <p style={{ margin: "4px 0", color: "#68717c", fontSize: 13 }}>{event.note}</p> : null}
              <small style={{ color: "#68717c" }}>{dateLabel(event.created_at)}</small>
            </li>)}
          </ol> : <p>Ainda não existem actualizações posteriores à criação do pedido.</p>}
        </section>
      </div>
    </main>
  );
}
