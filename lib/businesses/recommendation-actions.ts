"use server";

import { createHash, randomBytes, randomUUID } from "node:crypto";
import { revalidatePath } from "next/cache";
import { headers } from "next/headers";
import { requireNormalAccount } from "@/lib/auth/access";
import { isUuid } from "@/lib/businesses/trust";
import { isEmailConfigured, sendTransactionalEmail } from "@/lib/email/resend";
import { MAX_REQUEST_FILE_BYTES } from "@/lib/publications/attachment-limits";
import { getSiteUrl } from "@/lib/security/site-url";

export type RecommendationResult = { error?: string; message?: string; link?: string; href?: string };

const page = "/dashboard/confianca/recomendacoes";
const bucket = "business-recommendations";
const sha256 = (value: string | Uint8Array) => createHash("sha256").update(value).digest("hex");
const text = (formData: FormData, name: string) => { const value = formData.get(name); return typeof value === "string" ? value.trim() : ""; };

const errors: [string, string][] = [
  ["CERTIFIED_PUBLIC_BUSINESS_REQUIRED", "O Perfil de Capacidade exige certificação activa e perfil público."],
  ["CERTIFIED_BUSINESS_REQUIRED", "Só uma empresa certificada, com a certificação activa, pode pedir cartas."],
  ["SELF_RECOMMENDATION_NOT_ALLOWED", "A empresa não pode recomendar-se a si própria."],
  ["RECOMMENDER_NOT_FOUND", "A empresa escolhida já não está disponível. Convide-a por email."],
  ["INVALID_EXTERNAL_INVITATION", "Indique um email válido."],
  ["INVALID_RELATIONSHIP_DESCRIPTION", "Descreva a relação comercial em 8 a 1.000 caracteres."],
  ["APPROVED_TEXT_LENGTH_INVALID", "O texto da carta deve ter entre 30 e 12.000 caracteres."],
  ["RECOMMENDER_BUSINESS_ACCESS_REQUIRED", "Só o titular ou um administrador da empresa pode aceitar este convite."],
  ["RECOMMENDER_APPROVAL_ACCESS_REQUIRED", "Só o titular ou um administrador da empresa emissora pode responder, e apenas uma vez."],
  ["RECOMMENDER_REVOCATION_ACCESS_REQUIRED", "Só o titular ou um administrador da empresa emissora pode revogar a carta."],
  ["INVITATION_INVALID_OR_EXPIRED", "O convite expirou, foi enviado para outro email ou a sua empresa já tem um pedido desta empresa."],
];
const failure = (message: string): RecommendationResult => ({ error: errors.find(([code]) => message.includes(code))?.[1] ?? "Não foi possível concluir a operação. Actualize a página e tente novamente." });

/** The platform may set another validity; without one an invitation lasts two weeks. */
function invitationHours() {
  const configured = Number(process.env.BUSINESS_RECOMMENDATION_INVITE_TTL_HOURS);
  return Number.isSafeInteger(configured) && configured > 0 ? configured : 14 * 24;
}

async function absoluteUrl(path: string) {
  return new URL(path, getSiteUrl((await headers()).get("origin"))).toString();
}

export async function searchRecommenders(query: string, businessId: string): Promise<{ id: string; name: string; location: string | null }[]> {
  const term = String(query).replace(/[%,_()\\]/g, " ").trim().slice(0, 80);
  if (term.length < 2 || !isUuid(businessId)) return [];
  const { supabase } = await requireNormalAccount();
  const { data } = await supabase.from("businesses").select("id,name,location").eq("is_public", true).is("archived_at", null).neq("id", businessId).ilike("name", `%${term}%`).order("name").limit(10);
  return data ?? [];
}

export async function requestRecommendation(formData: FormData): Promise<RecommendationResult> {
  const { supabase } = await requireNormalAccount();
  const businessId = text(formData, "businessId");
  const recommenderId = text(formData, "recommenderBusinessId") || null;
  const email = recommenderId ? null : text(formData, "invitedEmail").toLowerCase() || null;
  if (!isUuid(businessId) || (recommenderId && !isUuid(recommenderId)) || (!recommenderId && !email)) return { error: "Escolha uma empresa registada ou indique o email da empresa a convidar." };

  const existing = recommenderId
    ? (await supabase.from("business_recommendations").select("id,status").eq("beneficiary_business_id", businessId).eq("recommender_business_id", recommenderId).maybeSingle()).data
    : null;
  if (existing?.status === "pending") return { error: "Já existe um pedido à espera de resposta desta empresa." };
  if (existing?.status === "approved") {
    // A repeated request only collects the approved version; it never reopens the approval.
    const { error } = await supabase.rpc("collect_business_recommendation", { p_recommendation_id: existing.id });
    return error ? failure(error.message) : { message: "Esta empresa já aprovou uma carta. A versão aprovada continua disponível.", href: "/dashboard/recomendacoes/" + existing.id };
  }

  const token = email ? randomBytes(32).toString("hex") : null;
  const { data: id, error } = await supabase.rpc("create_business_recommendation_request", {
    p_beneficiary_business_id: businessId, p_recommender_business_id: recommenderId, p_invited_email: email,
    p_invitation_token_hash: token ? sha256(token) : null,
    p_invitation_expires_at: token ? new Date(Date.now() + invitationHours() * 3_600_000).toISOString() : null,
    p_relationship_description: text(formData, "relationshipDescription"), p_proposed_text: text(formData, "proposedText") || null,
  });
  if (error || !id) return failure(error?.message ?? "");
  revalidatePath(page);
  if (!token || !email) return { message: "Pedido enviado. A empresa foi notificada." };

  const link = await absoluteUrl("/convites/recomendacao/" + token);
  if (isEmailConfigured()) {
    const { data: business } = await supabase.from("businesses").select("name").eq("id", businessId).maybeSingle();
    const name = business?.name ?? "Uma empresa";
    try {
      await sendTransactionalEmail({
        to: email, subject: `${name} pediu uma carta de recomendação`,
        body: `${name} indicou a sua empresa como cliente e pediu uma carta de recomendação através do MozEmpresas.\n\nEntre ou crie conta com este endereço de email para responder. Pode alterar o texto ou recusar. Se não conhece esta empresa, ignore a mensagem.`,
        action: { label: "Responder ao pedido", url: link }, idempotencyKey: "recommendation-invite-" + sha256(token),
      });
      return { message: "Convite enviado por email. Também pode partilhar a ligação.", link };
    } catch {
      return { message: "O pedido ficou registado, mas o email não foi enviado. Partilhe a ligação com a empresa.", link };
    }
  }
  return { message: "Pedido registado. Partilhe a ligação com a empresa; só abre com o email indicado.", link };
}

export async function acceptRecommendationInvitation(formData: FormData): Promise<RecommendationResult> {
  const { supabase } = await requireNormalAccount();
  const token = text(formData, "token");
  const businessId = text(formData, "recommenderBusinessId");
  if (!/^[0-9a-f]{64}$/.test(token) || !isUuid(businessId)) return { error: "Convite ou empresa inválida." };
  const { error } = await supabase.rpc("accept_business_recommendation_invitation", { p_token_hash: sha256(token), p_recommender_business_id: businessId });
  if (error) return failure(error.message);
  revalidatePath(page);
  return { message: "Convite aceite. Já pode responder ao pedido.", href: page + "?empresa=" + businessId };
}

export async function respondToRecommendation(formData: FormData): Promise<RecommendationResult> {
  const { supabase } = await requireNormalAccount();
  const id = text(formData, "recommendationId");
  const decision = text(formData, "decision");
  if (!isUuid(id) || !["approve_text", "upload_document", "decline"].includes(decision)) return failure("");
  let path: string | null = null;
  let fingerprint: string | null = null;
  if (decision === "upload_document") {
    const file = formData.get("document");
    if (!(file instanceof File) || !file.size || file.size > MAX_REQUEST_FILE_BYTES) return { error: "Escolha um PDF até 4 MB." };
    const bytes = new Uint8Array(await file.arrayBuffer());
    if (Buffer.from(bytes.subarray(0, 5)).toString("latin1") !== "%PDF-") return { error: "O ficheiro tem de ser um PDF." };
    fingerprint = sha256(bytes);
    path = `recommendations/${id}/${randomUUID()}.pdf`;
    const { error } = await supabase.storage.from(bucket).upload(path, bytes, { contentType: "application/pdf", upsert: false });
    if (error) return failure("RECOMMENDER_APPROVAL_ACCESS_REQUIRED");
  }
  const { error } = await supabase.rpc("respond_to_business_recommendation", {
    p_recommendation_id: id, p_decision: decision, p_approved_text: decision === "approve_text" ? text(formData, "approvedText") : null,
    p_document_path: path, p_share_in_capability_profile: decision === "approve_text" && formData.get("share") === "on", p_document_sha256: fingerprint,
  });
  if (error) return failure(error.message);
  revalidatePath(page);
  return { message: decision === "decline" ? "Pedido recusado. A empresa foi avisada." : "Carta aprovada. A empresa foi avisada." };
}

export async function revokeRecommendation(formData: FormData): Promise<RecommendationResult> {
  const { supabase } = await requireNormalAccount();
  const id = text(formData, "recommendationId");
  const reason = text(formData, "reason");
  if (!isUuid(id) || reason.length < 8 || reason.length > 500) return { error: "Indique o motivo (mínimo 8 caracteres)." };
  const { error } = await supabase.rpc("revoke_business_recommendation", { p_recommendation_id: id, p_reason: reason });
  if (error) return failure(error.message);
  revalidatePath(page);
  return { message: "Carta revogada. Deixou de constar dos perfis partilhados." };
}

export async function createCapabilityShare(formData: FormData): Promise<RecommendationResult> {
  const { supabase } = await requireNormalAccount();
  const businessId = text(formData, "businessId");
  const expires = text(formData, "expiresOn");
  if (!isUuid(businessId) || (expires && !/^\d{4}-\d{2}-\d{2}$/.test(expires))) return { error: "Verifique a data de validade." };
  const token = randomBytes(32).toString("hex");
  const { error } = await supabase.rpc("create_business_capability_profile_share", {
    p_business_id: businessId, p_token_hash: sha256(token), p_expires_at: expires ? `${expires}T23:59:59+02:00` : null,
    p_options: {
      contacts: formData.get("contacts") === "on", certifications: formData.get("certifications") === "on",
      recommendations: formData.getAll("recommendations").filter(isUuid),
    },
  });
  if (error) return error.message.includes("INVALID_CAPABILITY") ? { error: "A validade tem de ser uma data futura." } : failure(error.message);
  revalidatePath(page);
  return { message: "Ligação criada. Guarde-a agora: por segurança, não volta a ser apresentada.", link: await absoluteUrl("/perfil-capacidade/" + token) };
}

export async function revokeCapabilityShare(formData: FormData): Promise<RecommendationResult> {
  const { supabase } = await requireNormalAccount();
  const id = text(formData, "shareId");
  if (!isUuid(id)) return failure("");
  const { error } = await supabase.rpc("revoke_business_capability_profile_share", { p_share_id: id });
  if (error) return failure(error.message);
  revalidatePath(page);
  return { message: "Ligação revogada." };
}
