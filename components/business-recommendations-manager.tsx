"use client";

import { useState } from "react";
import {
  collectBusinessRecommendation,
  createBusinessCapabilityProfileShare,
  createBusinessRecommendationRequest,
  respondToBusinessRecommendation,
  revokeBusinessCapabilityProfileShare,
  revokeBusinessRecommendation,
} from "@/lib/businesses/recommendation-actions";

export type BusinessRecommendationRow = { id:string; beneficiary_business_id:string; recommender_business_id:string|null; invited_email:string|null; relationship_description:string; proposed_text:string|null; approved_text:string|null; approved_document_path:string|null; share_in_capability_profile:boolean; status:string; approved_version:number; created_at:string };
export type BusinessProfileShareRow = { id:string; created_at:string; expires_at:string|null; revoked_at:string|null };
export type BusinessOption = { id: string; name: string };
type Recommendation = {
  id: string;
  beneficiary_business_id: string;
  recommender_business_id: string | null;
  invited_email: string | null;
  relationship_description: string;
  proposed_text: string | null;
  approved_text: string | null;
  approved_document_path: string | null;
  share_in_capability_profile: boolean;
  status: string;
  approved_version: number;
  created_at: string;
};
type Share = { id: string; created_at: string; expires_at: string | null; revoked_at: string | null };

export function BusinessRecommendationsManager({
  businessId, businesses, recommendations, shares,
}: {
  businessId: string;
  businesses: BusinessOption[];
  recommendations: Recommendation[];
  shares: Share[];
}) {
  const [notice, setNotice] = useState("");
  const [inviteLink, setInviteLink] = useState("");
  const [collected, setCollected] = useState<Record<string, { text: string | null; url: string | null; version: number }>>({});
  const [profileLink, setProfileLink] = useState("");
  const [busy, setBusy] = useState(false);

  async function submitRequest(form: HTMLFormElement) {
    setBusy(true); setNotice(""); setInviteLink("");
    const result = await createBusinessRecommendationRequest(new FormData(form));
    setBusy(false);
    if (result?.error) { setNotice(result.error); return; }
    if (result?.success) {
      if ("alreadyCollected" in result && result.alreadyCollected) {
        setCollected((current) => ({ ...current, [result.recommendation.id]: {
          text: result.recommendation.approved_text,
          url: result.documentUrl,
          version: result.recommendation.approved_version,
        }}));
        setNotice("Pedido repetido: a versão anteriormente aprovada foi apenas recolhida. Não foi aberta uma nova aprovação.");
      } else if ("invitationToken" in result && result.invitationToken) {
        setInviteLink(window.location.origin + "/convites/recomendacao/" + result.invitationToken);
        setNotice("Pedido criado. Partilhe a ligação segura com a empresa convidada; o acesso exige autenticação com o email indicado.");
      } else {
        setNotice("Pedido de recomendação registado junto da empresa seleccionada.");
      }
      form.reset();
    }
  }

  async function submitResponse(form: HTMLFormElement) {
    setBusy(true); setNotice("");
    const result = await respondToBusinessRecommendation(new FormData(form));
    setBusy(false);
    setNotice(result?.error ?? (result?.success ? "Decisão registada." : "Não foi possível concluir a operação."));
    if (result?.success) form.reset();
  }

  async function collect(id: string) {
    setBusy(true); setNotice("");
    const form = new FormData(); form.set("recommendationId", id);
    const result = await collectBusinessRecommendation(form);
    setBusy(false);
    if (result?.error) { setNotice(result.error); return; }
    setCollected((current) => ({ ...current, [id]: {
      text: result.recommendation.approved_text,
      url: result.documentUrl,
      version: result.recommendation.approved_version,
    }}));
    setNotice("Versão aprovada recolhida. O registo original e a sua aprovação foram preservados.");
  }

  async function createShare() {
    setBusy(true); setNotice(""); setProfileLink("");
    const form = new FormData(); form.set("businessId", businessId);
    const result = await createBusinessCapabilityProfileShare(form);
    setBusy(false);
    if (result?.error) { setNotice(result.error); return; }
    if (result?.success) {
      setProfileLink(window.location.origin + result.shareUrl);
      setNotice("Perfil de capacidade criado. Partilhe a ligação apenas com destinatários de confiança.");
    }
  }

  async function revokeShare(id: string) {
    setBusy(true); setNotice("");
    const form = new FormData(); form.set("shareId", id);
    const result = await revokeBusinessCapabilityProfileShare(form);
    setBusy(false);
    setNotice(result?.error ?? "Ligação revogada.");
  }

  async function revokeRecommendation(id: string) {
    const reason = window.prompt("Justificação para revogar esta recomendação:");
    if (!reason) return;
    setBusy(true); setNotice("");
    const form = new FormData(); form.set("recommendationId", id); form.set("reason", reason);
    const result = await revokeBusinessRecommendation(form);
    setBusy(false);
    setNotice(result?.error ?? "Recomendação revogada; deixará de constar dos perfis partilhados.");
  }

  const incoming = recommendations.filter((r) => r.recommender_business_id === businessId);
  const outgoing = recommendations.filter((r) => r.beneficiary_business_id === businessId);
  const nameOf = (id: string | null) => businesses.find((b) => b.id === id)?.name ?? "Empresa convidada";
  const recommenderOptions = [
    ...businesses.filter((b) => b.id !== businessId),
    ...outgoing.filter((r) => r.recommender_business_id && !businesses.some((b) => b.id === r.recommender_business_id))
      .map((r) => ({ id: r.recommender_business_id as string, name: "Empresa recomendante (pedido anterior)" })),
  ];

  return (
    <section className="business-manage-card" style={{marginTop:20}}>
      <div className="business-manage-card-head">
        <div><span className="dashboard-kicker">Benefício de empresa certificada</span><h2>Recomendações empresariais</h2>
          <p>Solicite cartas a empresas que foram suas clientes. A empresa recomendante controla a versão final e a respectiva identidade.</p></div>
      </div>
      {notice && <p className="notice" role="status">{notice}</p>}
      {inviteLink && <div className="business-manage-signal"><strong>Ligação segura do convite</strong><p style={{overflowWrap:"anywhere"}}>{inviteLink}</p><button className="btn" type="button" onClick={() => navigator.clipboard?.writeText(inviteLink)}>Copiar ligação</button></div>}

      <form className="responsive-form-card" onSubmit={(event) => {event.preventDefault(); void submitRequest(event.currentTarget);}}>
        <h3>Solicitar nova recomendação</h3>
        <input type="hidden" name="beneficiaryBusinessId" value={businessId}/>
        <label>Empresa que foi sua cliente (já registada)</label>
        <select name="recommenderBusinessId" defaultValue="">
          <option value="">Convidar uma empresa por email</option>
          {recommenderOptions.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}
        </select>
        <label>Email corporativo da empresa convidada</label>
        <input type="email" name="invitedEmail" placeholder="nome@empresa.co.mz"/>
        <label>Descrição da relação comercial (necessária apenas no primeiro pedido)</label>
        <textarea name="relationshipDescription" minLength={8} maxLength={1000} rows={3} placeholder="Descreva os serviços prestados, fornecimentos ou a relação de cliente."/>
        <label>Texto proposto (opcional)</label>
        <textarea name="proposedText" maxLength={12000} rows={4} placeholder="Rascunho para apreciação. A empresa recomendante pode alterar ou rejeitar integralmente."/>
        <button className="btn primary" type="submit" disabled={busy}>Enviar pedido</button>
      </form>

      <div className="business-manage-signals" style={{marginTop:20}}>
        <div className="business-manage-signal"><strong>Pedidos enviados · {outgoing.length}</strong>
          {outgoing.length ? outgoing.map((r) => <div key={r.id} style={{paddingTop:12}}>
            <b>{r.recommender_business_id ? nameOf(r.recommender_business_id) : r.invited_email}</b>
            <span>{r.relationship_description}</span>
            <span>Estado: {r.status === "pending" ? "A aguardar resposta" : r.status === "approved" ? "Aprovada" : r.status === "declined" ? "Recusada" : "Revogada"}</span>
            {r.status === "approved" && <><button className="btn" type="button" disabled={busy} onClick={() => void collect(r.id)}>Recolher versão aprovada</button><a className="text-link" href={"/dashboard/recomendacoes/" + r.id}>Abrir carta aprovada com identidade corporativa →</a></>}
            {collected[r.id] && <div className="business-manage-signal"><strong>Versão {collected[r.id].version}</strong>
              {collected[r.id].text && <p>{collected[r.id].text}</p>}
              {collected[r.id].url && <a className="text-link" href={collected[r.id].url} target="_blank" rel="noreferrer">Abrir documento PDF aprovado</a>}
            </div>}
          </div>) : <span>Ainda não existem pedidos enviados.</span>}
        </div>
        <div className="business-manage-signal"><strong>Pedidos recebidos · {incoming.length}</strong>
          {incoming.length ? incoming.map((r) => <div key={r.id} style={{paddingTop:12}}>
            <b>{nameOf(r.beneficiary_business_id)}</b><span>{r.relationship_description}</span>
            {r.status === "pending" ? <form className="responsive-form-card" onSubmit={(event) => {event.preventDefault(); void submitResponse(event.currentTarget);}}>
              <input type="hidden" name="recommendationId" value={r.id}/>
              <label>Texto final a aprovar (mínimo 30 caracteres)</label>
              <textarea name="approvedText" rows={5} defaultValue={r.proposed_text ?? ""}/>
              <label><input type="checkbox" name="shareInCapabilityProfile"/> Autorizar a apresentação deste texto no Perfil de Capacidade da empresa cliente</label>
              <button className="btn primary" name="decision" value="approve_text" type="submit" disabled={busy}>Aprovar texto final</button>
              <label>Ou carregar documento final assinado/emitido pela empresa</label>
              <input type="file" name="document" accept="application/pdf"/>
              <button className="btn" name="decision" value="upload_document" type="submit" disabled={busy}>Aprovar e carregar PDF</button>
              <button className="btn" name="decision" value="decline" type="submit" disabled={busy}>Recusar pedido</button>
            </form> : <span>Estado: {r.status === "approved" ? "Aprovada" : r.status === "declined" ? "Recusada" : "Revogada"}</span>}
            {r.status === "approved" && <><a className="text-link" href={"/dashboard/recomendacoes/" + r.id}>Ver documento aprovado →</a><button className="btn" type="button" disabled={busy} onClick={() => void revokeRecommendation(r.id)}>Revogar recomendação</button></>}
          </div>) : <span>Ainda não existem pedidos recebidos.</span>}
        </div>
      </div>

      <div className="business-manage-card-head" style={{marginTop:24}}>
        <div><span className="dashboard-kicker">Apresentação comercial</span><h2>Perfil de Capacidade Empresarial</h2>
          <p>Uma ligação partilhável com dados autorizados, indicadores activos e recomendações cujo emissor autorizou a divulgação.</p></div>
      </div>
      <button className="btn primary" type="button" disabled={busy} onClick={() => void createShare()}>Criar ligação do perfil</button>
      {profileLink && <div className="business-manage-signal"><strong>Ligação do perfil</strong><p style={{overflowWrap:"anywhere"}}>{profileLink}</p><button className="btn" type="button" onClick={() => navigator.clipboard?.writeText(profileLink)}>Copiar ligação</button></div>}
      {shares.length > 0 && <div className="business-manage-signals" style={{marginTop:14}}>
        <strong>Ligações existentes</strong>
        {shares.map((s) => <div className="business-manage-signal" key={s.id}><span>Criada em {new Date(s.created_at).toLocaleString("pt-MZ")} · {s.revoked_at ? "Revogada" : s.expires_at ? "Com validade definida" : "Sem expiração configurada"}</span>
          {!s.revoked_at && <button className="btn" type="button" disabled={busy} onClick={() => void revokeShare(s.id)}>Revogar ligação</button>}
        </div>)}
      </div>}
    </section>
  );
}
