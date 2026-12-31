export const dynamic = "force-dynamic";

import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import styles from "@/components/operations.module.css";
import { TrustDocumentUpload } from "@/components/trust-documents";
import { itemState, trustDocumentColumns, TrustDocumentList, type TrustDocument, type TrustItem } from "@/components/trust-request-documents";
import { decideTrustRequest, saveTrustItem } from "@/lib/admin/trust-actions";
import { getPlatformPermissionContext } from "@/lib/auth/platform-permissions";
import { dateLabel, isUuid, priceLabel, trustDecisions, trustErrorMessage, trustKinds, trustStatuses, type TrustKind } from "@/lib/businesses/trust";

const eventLabels: Record<string, string> = { DOCUMENT_ADDED: "Documento enviado", DOCUMENT_REMOVED: "Documento removido", DOCUMENT_OPENED: "Documento aberto", DELIVERABLE_ADDED: "Ficheiro do dossier acrescentado", CHECKLIST_CHANGED: "Lista de documentos alterada", PAYMENT_VOIDED: "Pagamento não concluído", PAYMENT_REFUNDED: "Pagamento devolvido" };
const orderLabels: Record<string, string> = { PENDING_PAYMENT: "A aguardar confirmação", PAID: "Pago", PROCESSING: "Pago", COMPLETED: "Pago · serviço concluído", CANCELLED: "Cancelado", FAILED: "Falhou" };

export default async function TrustReviewDetail({ params, searchParams }: { params: Promise<{ id: string }>; searchParams?: Promise<{ ok?: string; erro?: string }> }) {
  const { id } = await params;
  const query = searchParams ? await searchParams : {};
  const { supabase, authorized } = await getPlatformPermissionContext("trust.review");
  if (!authorized) redirect("/dashboard/admin");
  if (!isUuid(id)) notFound();
  const { data: request } = await supabase.from("business_trust_requests").select("id,business_id,kind,status,order_id,tender_title,tender_entity,tender_reference,tender_deadline,tender_scope,submission_note,decision_reason,valid_until,created_at").eq("id", id).maybeSingle();
  if (!request) notFound();
  const kind = request.kind as TrustKind;
  const [{ data: business }, { data: items }, { data: documents, error: documentsError }, { data: events }, { data: setting }, { data: payment }] = await Promise.all([
    supabase.from("businesses").select("name,slug,location,phone,email,website,is_public").eq("id", request.business_id).maybeSingle(),
    supabase.from("business_trust_checklist_items").select("id,label,not_applicable").eq("request_id", id).order("position"),
    supabase.from("business_trust_documents").select(trustDocumentColumns).eq("request_id", id).order("created_at"),
    supabase.from("business_trust_events").select("id,event_type,to_status,actor_user_id,note,created_at").eq("request_id", id).order("created_at", { ascending: false }).limit(200),
    supabase.from("business_trust_settings").select("validity_days").eq("kind", kind).maybeSingle(),
    supabase.rpc("admin_business_trust_payment", { p_request_id: id }),
  ]);
  const actorIds = [...new Set((events ?? []).map((event) => event.actor_user_id).filter((value): value is string => Boolean(value)))].slice(0, 200);
  const { data: people } = actorIds.length ? await supabase.rpc("admin_resolve_user_identities", { p_user_ids: actorIds }) : { data: [] };
  const names = new Map<string, string>((people ?? []).map((person: { user_id: string; full_name: string | null; email: string | null }) => [person.user_id, person.full_name || person.email || "Conta"]));
  const files = (documents ?? []) as TrustDocument[];
  const checklist = (items ?? []) as TrustItem[];
  const decisions = trustDecisions[request.status] ?? [];
  const preparing = kind === "DOSSIER" && ["IN_PREPARATION", "IN_REVIEW"].includes(request.status);
  const itemsEditable = ["DOCUMENTS_PENDING", "UNDER_REVIEW", "IN_PREPARATION", "IN_REVIEW"].includes(request.status);
  const order = payment as { status: string; amount_mzn: number; payment_method: string; created_at: string } | null;

  return <main className="dashboard-main admin-workspace"><div className="dashboard-content">
    <header className="dashboard-topbar"><div className="dashboard-welcome"><span className="dashboard-kicker">{trustKinds[kind].request}</span><h1>{business?.name ?? "Empresa"}</h1><p>{request.tender_title ? `${request.tender_title} · ${request.tender_entity}${request.tender_reference ? " · " + request.tender_reference : ""} · prazo ${dateLabel(request.tender_deadline)}` : `Pedido em ${dateLabel(request.created_at)}`}</p></div><Link className="btn" href="/dashboard/admin/confianca">Voltar à fila</Link></header>
    {query.erro ? <p role="alert" className="form-error">{trustErrorMessage(query.erro)}</p> : query.ok ? <p role="status" className="account-success">Alteração guardada e registada no histórico.</p> : null}

    <section className={styles.panel} aria-labelledby="review-state"><div className={styles.itemHead}><h2 id="review-state">Estado</h2><span className={styles.status} data-tone={trustStatuses[request.status]?.tone}>{trustStatuses[request.status]?.label}</span></div>
      <div className={styles.meta}><span>Pagamento: {order ? `${orderLabels[order.status] ?? order.status} · ${priceLabel(order.amount_mzn)} · ${order.payment_method === "CREDITS" ? "créditos" : "pagamento directo"}` : "por efectuar"}</span>{business?.location ? <span>{business.location}</span> : null}{business?.phone ? <span>{business.phone}</span> : null}{business?.email ? <span>{business.email}</span> : null}{business?.is_public ? <Link href={"/empresas/" + business.slug}>Ver perfil</Link> : null}</div>
      {request.tender_scope ? <p className={styles.text}><strong>Âmbito:</strong> {request.tender_scope}</p> : null}
      {request.submission_note ? <p className={styles.text}><strong>Nota da empresa:</strong> {request.submission_note}</p> : null}
      {request.decision_reason ? <p className={styles.text}><strong>Última decisão:</strong> {request.decision_reason}</p> : null}
      {decisions.length ? <form action={decideTrustRequest} className={styles.form}><input type="hidden" name="requestId" value={id} />
        <label>Decisão<select name="action" required defaultValue=""><option value="" disabled>Escolher</option>{decisions.map((decision) => <option key={decision.action} value={decision.action}>{decision.label}</option>)}</select></label>
        {request.status === "UNDER_REVIEW" ? <label>Válido até (só para aprovar)<input name="validUntil" type="date" min={new Date().toISOString().slice(0, 10)} /></label> : null}
        <label className={styles.wide}>Justificação (a empresa recebe este texto)<textarea name="reason" required minLength={8} maxLength={1000} /></label>
        {request.status === "UNDER_REVIEW" ? <p className={`${styles.hint} ${styles.wide}`}>{setting?.validity_days ? `Sem data, a validade é de ${setting.validity_days} dias.` : "Sem data, a classificação fica sem prazo."}{kind === "CERTIFIED" ? " Nunca ultrapassa a validade do certificado." : ""} A aprovação conclui o serviço e o pagamento deixa de poder ser devolvido por aqui.</p> : null}
        <div className={styles.actions}><button className="btn primary" type="submit">Registar decisão</button></div>
      </form> : null}
    </section>

    <section className={styles.panel} aria-labelledby="review-documents"><h2 id="review-documents">Documentos da empresa</h2>
      {documentsError ? <p role="alert">Não foi possível carregar os documentos.</p> : <TrustDocumentList documents={files.filter((file) => !file.deliverable)} requestId={id} removable={false} empty="A empresa ainda não enviou documentos." />}
      {checklist.length ? <div className={styles.list}>{checklist.map((item) => <form action={saveTrustItem} className={styles.itemHead} key={item.id}><input type="hidden" name="requestId" value={id} /><input type="hidden" name="itemId" value={item.id} /><input type="hidden" name="notApplicable" value={item.not_applicable ? "false" : "true"} /><span>{item.label} · <strong>{itemState(item, files)}</strong></span>{itemsEditable ? <button className="btn" type="submit">{item.not_applicable ? "Voltar a pedir" : "Não aplicável"}</button> : null}</form>)}</div> : null}
      {itemsEditable ? <form action={saveTrustItem} className={styles.form}><input type="hidden" name="requestId" value={id} /><label>Acrescentar documento à lista<input name="label" required minLength={2} maxLength={200} /></label><div className={styles.actions}><button className="btn" type="submit">Acrescentar</button></div></form> : null}
    </section>

    {kind === "DOSSIER" ? <section className={styles.panel} aria-labelledby="review-dossier"><h2 id="review-dossier">Dossier preparado</h2><p className={styles.hint}>A empresa só vê estes ficheiros depois da entrega.</p>
      <TrustDocumentList documents={files.filter((file) => file.deliverable)} requestId={id} removable={preparing} empty="Ainda não há ficheiros preparados." />
      {preparing ? <TrustDocumentUpload requestId={id} businessId={request.business_id} deliverable /> : null}
    </section> : null}

    <section className={styles.panel} aria-labelledby="review-history"><h2 id="review-history">Histórico</h2><ol className={styles.history}>{(events ?? []).map((event) => <li key={event.id}><strong>{event.event_type === "STATUS" ? trustStatuses[event.to_status ?? ""]?.label : eventLabels[event.event_type] ?? event.event_type}</strong> <small>{event.actor_user_id ? names.get(event.actor_user_id) ?? "Conta" : "Sistema"} · {dateLabel(event.created_at, true)}</small>{event.note ? <p>{event.note}</p> : null}</li>)}</ol></section>
  </div></main>;
}
