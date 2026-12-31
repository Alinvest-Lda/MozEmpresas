export const dynamic = "force-dynamic";

import { moderateListing } from "@/lib/admin/actions";
import { getPlatformPermissionContext, hasCurrentPlatformPermission } from "@/lib/auth/platform-permissions";
import { redirect } from "next/navigation";
import { Button, Field, Input, Select } from "@/components/ui";

type SearchParams = Promise<{ q?: string; status?: string; page?: string; result?: string }>;

const listingStatusLabels: Record<string, string> = { DRAFT: "Rascunho", PUBLISHED: "Publicada", PAUSED: "Pausada", SOLD_OUT: "Esgotada", ARCHIVED: "Arquivada" };
const listingStatuses = ["DRAFT", "PUBLISHED", "PAUSED", "SOLD_OUT", "ARCHIVED"] as const;

export default async function AdminOffersPage({ searchParams }: { searchParams?: SearchParams }) {
  const params = await searchParams;
  const query = (params?.q ?? "").trim().slice(0, 100);
  const status = listingStatuses.includes(params?.status as typeof listingStatuses[number]) ? params?.status as typeof listingStatuses[number] : "";
  const requestedPage = Number.parseInt(params?.page ?? "1", 10);
  const page = Number.isFinite(requestedPage) && requestedPage > 0 ? requestedPage : 1;
  const pageSize = 50;
  const { supabase, authorized } = await getPlatformPermissionContext("listings.view");
  if (!authorized) redirect("/dashboard/admin");
  const canManage = await hasCurrentPlatformPermission("listings.manage");

  let listingsQuery = supabase
    .from("listings")
    .select("id,title,type,status,business_id,created_at,businesses:business_id(name)", { count: "exact" })
    .order("created_at", { ascending: false });
  if (query) listingsQuery = listingsQuery.ilike("title", `%${query.replace(/[%_]/g, "\\$&")}%`);
  if (status) listingsQuery = listingsQuery.eq("status", status);
  const { data: listings, count, error } = await listingsQuery.range((page - 1) * pageSize, page * pageSize - 1);
  const total = count ?? 0;
  const pages = Math.max(1, Math.ceil(total / pageSize));
  const safePage = Math.min(page, pages);
  const result = params?.result === "success" || params?.result === "error" ? params.result : "";
  const listingIds = (listings ?? []).map((listing) => listing.id);
  const { data: moderationEvents, error: moderationEventsError } = listingIds.length
    ? await supabase.from("listing_moderation_events").select("id,listing_id,old_status,new_status,action_reason,created_at").in("listing_id", listingIds).order("created_at", { ascending: false })
    : { data: [], error: null };
  const eventsByListing = new Map<string, typeof moderationEvents>();
  for (const event of moderationEvents ?? []) {
    const existing = eventsByListing.get(event.listing_id) ?? [];
    eventsByListing.set(event.listing_id, [...existing, event]);
  }

  return <main className="dashboard-main admin-workspace"><div className="dashboard-content">
    <header className="dashboard-topbar">
        <div><span className="dashboard-kicker">Moderação · Marketplace</span><h1>Gestão de ofertas</h1><p>Pesquise e modere o inventário completo. A listagem é paginada e não depende das ofertas mais recentes.</p></div>
        <a className="btn" href="/dashboard/admin">Voltar ao painel</a>
        </header>
        <section className="dashboard-section">
      {result ? <div className="notice" role={result === "error" ? "alert" : "status"}>{result === "success" ? "Estado da oferta actualizado." : "Não foi possível actualizar a oferta. Verifique os dados e as permissões."}</div> : null}
      <form method="get" className="admin-offers-filters">
        <Field label="Pesquisar pelo título" htmlFor="offers-query">
          <Input id="offers-query" name="q" value={query} maxLength={100} placeholder="Ex.: material de escritório" />
        </Field>
        <Field label="Estado" htmlFor="offers-status">
          <Select id="offers-status" name="status" defaultValue={status}><option value="">Todos os estados</option>{listingStatuses.map((value)=><option value={value} key={value}>{listingStatusLabels[value]}</option>)}</Select>
        </Field>
        <Button variant="primary" type="submit">Filtrar</Button>
        <a className="ui-button ui-button-secondary" href="/dashboard/admin/ofertas">Limpar filtros</a>
      </form>
      <div className="directory-results-summary admin-offers-summary"><strong>{total.toLocaleString("pt-MZ")}</strong><span>ofertas encontradas · página {safePage} de {pages}</span></div>
      {error || moderationEventsError ? <div className="notice" role="alert">Não foi possível carregar integralmente as ofertas ou o respectivo histórico de moderação. Reveja as permissões e tente novamente.</div> : null}
      <div className="admin-request-list">
        {listings?.length ? listings.map((listing) => {
          const business = Array.isArray(listing.businesses) ? listing.businesses[0] : listing.businesses;
          return <article className="admin-request-card" key={listing.id}>
            <div className="admin-request-head">
              <div><span className="dashboard-kicker">{listing.type === "PRODUCT" ? "Produto" : listing.type === "SERVICE" ? "Serviço" : listing.type} · {business?.name || "Sem empresa associada"}</span><h3>{listing.title}</h3><small>Registada em {new Date(listing.created_at).toLocaleString("pt-MZ")}</small></div>
              <span className="tag">{listingStatusLabels[listing.status] ?? listing.status}</span>
            </div>
            {canManage ? <form action={async (formData) => { "use server"; const outcome = await moderateListing(formData); redirect(`/dashboard/admin/ofertas?result=${"error" in outcome ? "error" : "success"}&q=${encodeURIComponent(query)}&status=${encodeURIComponent(status)}&page=${safePage}`); }} className="admin-request-form admin-offer-moderation">
              <input type="hidden" name="listingId" value={listing.id} />
              <Field label="Estado da oferta" htmlFor={`offer-status-${listing.id}`}>
                <Select id={`offer-status-${listing.id}`} name="status" defaultValue={listing.status}>{listingStatuses.map((value)=><option value={value} key={value}>{listingStatusLabels[value]}</option>)}</Select>
              </Field>
              <Field label="Justificação obrigatória (mín. 8 caracteres)" htmlFor={`offer-reason-${listing.id}`}><Input id={`offer-reason-${listing.id}`} name="reason" required minLength={8} maxLength={500} placeholder="Motivo da decisão de moderação" /></Field>
              <Button variant="primary" type="submit">Actualizar estado</Button>
            </form> : null}
            <details className="admin-request-history"><summary>Histórico de moderação · {(eventsByListing.get(listing.id) ?? []).length} evento(s)</summary><div>{(eventsByListing.get(listing.id) ?? []).map((event) => <p key={event.id}><strong>{listingStatusLabels[event.old_status] ?? event.old_status} → {listingStatusLabels[event.new_status] ?? event.new_status}</strong> · {new Date(event.created_at).toLocaleString("pt-MZ")}<br />Motivo: {event.action_reason || "Registo anterior sem justificação disponível."}</p>)}</div></details>
          </article>;
        }) : !error ? <div className="admin-request-empty"><strong>Nenhuma oferta corresponde aos filtros.</strong><span>Altere o termo de pesquisa ou seleccione outro estado.</span></div> : null}
      </div>
      <nav aria-label="Paginação de ofertas" className="admin-offers-pagination">
        {safePage > 1 ? <a className="btn" href={`/dashboard/admin/ofertas?q=${encodeURIComponent(query)}&status=${encodeURIComponent(status)}&page=${safePage-1}`}>← Anterior</a> : <span />}
        <span className="muted">A mostrar {total ? ((safePage-1)*pageSize)+1 : 0}–{Math.min(safePage*pageSize,total)} de {total.toLocaleString("pt-MZ")}</span>
        {safePage < pages ? <a className="btn" href={`/dashboard/admin/ofertas?q=${encodeURIComponent(query)}&status=${encodeURIComponent(status)}&page=${safePage+1}`}>Seguinte →</a> : <span />}
      </nav>
    </section>
  </div></main>;
}
