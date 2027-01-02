import { loadPriceSurcharge, withSurcharge } from "@/lib/finance/surcharge";
import { getMpesaAvailability } from "@/lib/payments/mpesa-config";
export const dynamic = "force-dynamic";

import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { ConfirmForm } from "@/components/confirm-form";
import styles from "@/components/operations.module.css";
import { TrustDocumentUpload } from "@/components/trust-documents";
import { TrustPaymentForm } from "@/components/trust-payment-form";
import { itemState, trustDocumentColumns, TrustDocumentList, type TrustDocument, type TrustItem } from "@/components/trust-request-documents";
import { canManageBusiness } from "@/lib/businesses/permissions";
import { cancelTrustRequest, submitTrustRequest } from "@/lib/businesses/trust-actions";
import { dateLabel, isUuid, priceLabel, trustErrorMessage, trustKinds, trustStatuses, type TrustKind } from "@/lib/businesses/trust";
import { createClient } from "@/lib/supabase/server";

const notices: Record<string, string> = { cancelado: "Pedido cancelado.", enviado: "Documentos enviados. A equipa foi avisada e pode acompanhar aqui a decisão." };

export default async function TrustRequestPage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams?: Promise<{ ok?: string; erro?: string }> }) {
  const { id } = await params;
  const query = searchParams ? await searchParams : {};
  if (!isUuid(id)) notFound();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login?next=/dashboard/confianca/" + id);
  const { data: request } = await supabase.from("business_trust_requests").select("id,business_id,kind,status,service_id,payment_key,order_id,tender_title,tender_entity,tender_reference,tender_deadline,tender_scope,submission_note,decision_reason,valid_until,created_at").eq("id", id).maybeSingle();
  // Reviewers can read every request; this page is for whoever represents the company.
  if (!request || !(await canManageBusiness(supabase, user.id, request.business_id))) notFound();

  const [{ data: business }, { data: service }, { data: items }, { data: documents }, { data: events }, { data: archive }, { data: settings }] = await Promise.all([
    supabase.from("businesses").select("name").eq("id", request.business_id).maybeSingle(),
    supabase.from("platform_services").select("price").eq("id", request.service_id).maybeSingle(),
    supabase.from("business_trust_checklist_items").select("id,label,not_applicable").eq("request_id", id).order("position"),
    supabase.from("business_trust_documents").select(trustDocumentColumns).eq("request_id", id).order("created_at"),
    supabase.from("business_trust_events").select("id,to_status,note,created_at").eq("request_id", id).eq("event_type", "STATUS").order("created_at", { ascending: false }),
    supabase.from("business_trust_documents").select("storage_path,file_name").eq("business_id", request.business_id).eq("deliverable", false).neq("request_id", id).order("created_at", { ascending: false }).limit(100),
    supabase.from("user_payment_settings").select("mpesa_msisdn").eq("user_id", user.id).maybeSingle(),
  ]);
  const surcharge = await loadPriceSurcharge(supabase);
  const files = (documents ?? []) as TrustDocument[];
  const checklist = (items ?? []) as TrustItem[];
  const missing = checklist.filter((item) => itemState(item, files) === "Em falta");
  const editable = request.status === "DOCUMENTS_PENDING";
  const kind = request.kind as TrustKind;
  const used = new Set(files.map((file) => file.storage_path));
  const reusable = [...new Map((archive ?? []).filter((file) => !used.has(file.storage_path)).map((file) => [file.storage_path, file])).values()];
  const deliverables = files.filter((file) => file.deliverable);
  const status = trustStatuses[request.status];

  const mpesa = await getMpesaAvailability();
  return <main className="dashboard-main"><div className="dashboard-content">
    <header className="dashboard-topbar"><div><span className="dashboard-kicker">{business?.name}</span><h1>{request.tender_title ?? trustKinds[kind].request}</h1><p>{request.tender_entity ? `${request.tender_entity}${request.tender_reference ? " · " + request.tender_reference : ""} · prazo ${dateLabel(request.tender_deadline)}` : trustKinds[kind].description}</p></div><Link className="btn" href={"/dashboard/confianca?empresa=" + request.business_id}>Todos os pedidos</Link></header>
    {query.erro ? <p role="alert" className="form-error">{trustErrorMessage(query.erro)}</p> : query.ok && notices[query.ok] ? <p role="status" className="account-success">{notices[query.ok]}</p> : null}

    <section className={styles.panel} aria-labelledby="trust-state"><div className={styles.itemHead}><h2 id="trust-state">Estado</h2><span className={styles.status} data-tone={status?.tone}>{status?.label}</span></div>
      {request.decision_reason ? <p className={styles.text}><strong>Nota da equipa:</strong> {request.decision_reason}</p> : null}
      {request.status === "APPROVED" && request.valid_until ? <p>Válido até {dateLabel(new Date(new Date(request.valid_until).getTime() - 1000).toISOString())}.</p> : null}
      {request.status === "AWAITING_PAYMENT" ? request.order_id
        ? <p>O pagamento foi pedido e aguarda confirmação. <Link className="text-link" href="/dashboard/financeiro">Consultar o estado do pagamento</Link></p>
        : <><p>Valor: <strong>{priceLabel(service?.price == null ? null : withSurcharge(service.price, surcharge))}</strong>{service?.price ? <> ou <strong>{Math.ceil(Number(service.price)).toLocaleString("pt-MZ")} créditos</strong></> : null}. Os documentos só são pedidos depois do pagamento.</p>
          {service?.price ? <TrustPaymentForm serviceId={request.service_id} businessId={request.business_id} paymentKey={request.payment_key} savedMsisdn={settings?.mpesa_msisdn ?? ""} mpesaAvailable={mpesa.services} mpesaTestMode={mpesa.testMode} /> : <p role="alert" className="notice">O serviço está temporariamente indisponível para pagamento.</p>}
          <ConfirmForm action={cancelTrustRequest} message="Cancelar este pedido?"><input type="hidden" name="requestId" value={id} /><button className="btn" type="submit">Cancelar pedido</button></ConfirmForm></> : null}
      {request.status === "REJECTED" ? <p className={styles.hint}>Se tiver dúvidas sobre a decisão ou o pagamento, <Link className="text-link" href="/dashboard/suporte">contacte o suporte</Link>.</p> : null}
    </section>

    {deliverables.length ? <section className={styles.panel} aria-labelledby="trust-delivery"><h2 id="trust-delivery">Dossier entregue</h2><TrustDocumentList documents={deliverables} requestId={id} removable={false} empty="" /></section> : null}

    {request.order_id && request.status !== "AWAITING_PAYMENT" ? <section className={styles.panel} aria-labelledby="trust-documents"><h2 id="trust-documents">Documentos</h2>
      <p className={styles.hint}>Só a sua empresa e os responsáveis pela análise têm acesso. Cada abertura fica registada.</p>
      {checklist.length ? <ul className={styles.history}>{checklist.map((item) => <li key={item.id}>{item.label} · <strong>{itemState(item, files)}</strong></li>)}</ul> : null}
      <TrustDocumentList documents={files.filter((file) => !file.deliverable)} requestId={id} removable={editable} empty="Ainda não enviou documentos." />
      {editable ? <>
        <TrustDocumentUpload requestId={id} businessId={request.business_id} items={checklist.filter((item) => !item.not_applicable)} archive={reusable} certificates={kind === "CERTIFIED"} />
        <form action={submitTrustRequest} className={styles.form}><input type="hidden" name="requestId" value={id} />
          <label className={styles.wide}>Nota para a equipa{missing.length ? " (explique os documentos em falta)" : " (opcional)"}<textarea name="note" maxLength={1000} minLength={missing.length ? 10 : undefined} required={missing.length > 0} defaultValue={request.submission_note ?? ""} /></label>
          <div className={styles.actions}><button className="btn primary" type="submit" disabled={!files.some((file) => !file.deliverable)}>{kind === "DOSSIER" ? "Enviar para preparação" : "Enviar para análise"}</button></div>
        </form></> : null}
    </section> : null}

    {request.tender_scope ? <section className={styles.panel} aria-labelledby="trust-scope"><h2 id="trust-scope">Âmbito pedido</h2><p className={styles.text}>{request.tender_scope}</p></section> : null}
    <section className={styles.panel} aria-labelledby="trust-history"><h2 id="trust-history">Histórico</h2><ol className={styles.history}>{(events ?? []).map((event) => <li key={event.id}><strong>{trustStatuses[event.to_status ?? ""]?.label ?? event.to_status}</strong> <small>{dateLabel(event.created_at, true)}</small>{event.note ? <p>{event.note}</p> : null}</li>)}</ol></section>
  </div></main>;
}
