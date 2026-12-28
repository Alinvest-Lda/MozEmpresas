"use server";

import { createHash, randomBytes, randomUUID } from "node:crypto";
import { revalidatePath } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { requireNormalAccount } from "@/lib/auth/access";
import { canManageBusiness } from "@/lib/businesses/permissions";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const tokenHash = (value: string) => createHash("sha256").update(value).digest("hex");

export async function createBusinessRecommendationRequest(formData: FormData) {
  const { supabase, user } = await requireNormalAccount();
  const beneficiaryBusinessId = String(formData.get("beneficiaryBusinessId") || "").trim();
  const recommenderBusinessId = String(formData.get("recommenderBusinessId") || "").trim() || null;
  const invitedEmail = String(formData.get("invitedEmail") || "").trim().toLowerCase() || null;
  const relationshipDescription = String(formData.get("relationshipDescription") || "").trim();
  const proposedText = String(formData.get("proposedText") || "").trim() || null;

  if (!UUID.test(beneficiaryBusinessId) || (recommenderBusinessId && !UUID.test(recommenderBusinessId))
    || relationshipDescription.length < 8 || relationshipDescription.length > 1000
    || (proposedText && proposedText.length > 12000)
    || (recommenderBusinessId && invitedEmail) || (!recommenderBusinessId && !invitedEmail)) {
    return { error: "Verifique a empresa, o destinatário e a descrição da relação comercial." };
  }
  if (!(await canManageBusiness(supabase, user.id, beneficiaryBusinessId))) {
    return { error: "Não tem autorização para solicitar recomendações em nome desta empresa." };
  }

  let invitationToken: string | null = null;
  let invitationTokenHash: string | null = null;
  let invitationExpiresAt: string | null = null;
  if (!recommenderBusinessId) {
    const ttlHours = Number(process.env.BUSINESS_RECOMMENDATION_INVITE_TTL_HOURS);
    if (!Number.isInteger(ttlHours) || ttlHours < 1 || ttlHours > 720) {
      return { error: "O prazo das convites ainda não está configurado pela plataforma." };
    }
    invitationToken = randomBytes(32).toString("hex");
    invitationTokenHash = tokenHash(invitationToken);
    invitationExpiresAt = new Date(Date.now() + ttlHours * 60 * 60 * 1000).toISOString();
  }

  const { data: recommendationId, error } = await supabase.rpc("create_business_recommendation_request", {
    p_beneficiary_business_id: beneficiaryBusinessId,
    p_recommender_business_id: recommenderBusinessId,
    p_invited_email: invitedEmail,
    p_invitation_token_hash: invitationTokenHash,
    p_invitation_expires_at: invitationExpiresAt,
    p_relationship_description: relationshipDescription,
    p_proposed_text: proposedText,
  });
  if (error || !recommendationId) return { error: "Não foi possível registar o pedido de recomendação." };

  revalidatePath("/dashboard/empresas/" + beneficiaryBusinessId);
  return { success: true as const, recommendationId, invitationToken };
}

export async function acceptBusinessRecommendationInvitation(formData: FormData) {
  const { supabase } = await requireNormalAccount();
  const token = String(formData.get("token") || "").trim();
  const recommenderBusinessId = String(formData.get("recommenderBusinessId") || "").trim();
  if (!/^[0-9a-f]{64}$/i.test(token) || !UUID.test(recommenderBusinessId)) {
    return { error: "Convite ou empresa inválida." };
  }
  const { data, error } = await supabase.rpc("accept_business_recommendation_invitation", {
    p_token_hash: tokenHash(token),
    p_recommender_business_id: recommenderBusinessId,
  });
  if (error || !data) return { error: "O convite não está válido, expirou ou não corresponde à sua conta." };
  revalidatePath("/dashboard/empresas");
  return { success: true as const, recommendationId: data };
}

export async function respondToBusinessRecommendation(formData: FormData) {
  const { supabase } = await requireNormalAccount();
  const recommendationId = String(formData.get("recommendationId") || "").trim();
  const decision = String(formData.get("decision") || "").trim();
  const approvedText = String(formData.get("approvedText") || "").trim() || null;
  const shareInProfile = formData.get("shareInCapabilityProfile") === "on";
  if (!UUID.test(recommendationId) || !["approve_text", "upload_document", "decline"].includes(decision)) {
    return { error: "Decisão ou recomendação inválida." };
  }

  let documentPath: string | null = null;
  if (decision === "upload_document") {
    const document = formData.get("document");
    if (typeof File === "undefined" || !(document instanceof File) || document.size === 0
      || document.type !== "application/pdf") {
      return { error: "Carregue o documento final em formato PDF." };
    }
    documentPath = "recommendations/" + recommendationId + "/" + randomUUID() + ".pdf";
    const { error: uploadError } = await supabase.storage
      .from("business-recommendations")
      .upload(documentPath, document, { contentType: "application/pdf", upsert: false });
    if (uploadError) return { error: "Não foi possível carregar o documento privado." };
  }

  const { error } = await supabase.rpc("respond_to_business_recommendation", {
    p_recommendation_id: recommendationId,
    p_decision: decision,
    p_approved_text: decision === "approve_text" ? approvedText : null,
    p_document_path: documentPath,
    p_share_in_capability_profile: decision !== "decline" && shareInProfile,
  });
  if (error) return { error: "Não foi possível registar a decisão da empresa recomendante." };
  revalidatePath("/dashboard/empresas");
  return { success: true as const };
}

export async function collectBusinessRecommendation(formData: FormData) {
  const { supabase } = await requireNormalAccount();
  const recommendationId = String(formData.get("recommendationId") || "").trim();
  if (!UUID.test(recommendationId)) return { error: "Recomendação inválida." };
  const { data, error } = await supabase.rpc("collect_business_recommendation", {
    p_recommendation_id: recommendationId,
  });
  if (error || !data?.length) return { error: "A recomendação aprovada não está disponível para recolha." };
  revalidatePath("/dashboard/empresas");
  return { success: true as const, recommendation: data[0] };
}

export async function revokeBusinessRecommendation(formData: FormData) {
  const { supabase } = await requireNormalAccount();
  const recommendationId = String(formData.get("recommendationId") || "").trim();
  const reason = String(formData.get("reason") || "").trim();
  if (!UUID.test(recommendationId) || reason.length < 8 || reason.length > 500) {
    return { error: "Indique uma justificação válida para a revogação." };
  }
  const { error } = await supabase.rpc("revoke_business_recommendation", {
    p_recommendation_id: recommendationId,
    p_reason: reason,
  });
  if (error) return { error: "Não foi possível revogar a recomendação." };
  revalidatePath("/dashboard/empresas");
  return { success: true as const };
}

export async function createBusinessCapabilityProfileShare(formData: FormData) {
  const { supabase, user } = await requireNormalAccount();
  const businessId = String(formData.get("businessId") || "").trim();
  if (!UUID.test(businessId) || !(await canManageBusiness(supabase, user.id, businessId))) {
    return { error: "Não tem autorização para partilhar o perfil desta empresa." };
  }
  const siteUrl = process.env.NEXT_PUBLIC_SITE_URL;
  if (!siteUrl) return { error: "O endereço público da plataforma ainda não está configurado." };

  const { data: business, error: businessError } = await supabase
    .from("businesses")
    .select("id,name,slug,description,location,phone,email,website,logo_url,cover_url,category_id,is_public,archived_at")
    .eq("id", businessId)
    .maybeSingle();
  if (businessError || !business || !business.is_public || business.archived_at) {
    return { error: "A empresa precisa de ter um perfil público activo." };
  }

  const [{ data: category }, { data: tags }, { data: recommendations }] = await Promise.all([
    business.category_id
      ? supabase.from("business_categories").select("name").eq("id", business.category_id).maybeSingle()
      : Promise.resolve({ data: null }),
    supabase.from("business_special_tags").select("tag_key").eq("business_id", businessId)
      .eq("status", "active").in("tag_key", ["partner", "sponsor", "verified", "certified"]),
    supabase.from("business_recommendations")
      .select("approved_text,approved_version,recommender_business_id")
      .eq("beneficiary_business_id", businessId).eq("status", "approved")
      .eq("share_in_capability_profile", true).not("approved_text", "is", null),
  ]);

  const recommenderIds = [...new Set((recommendations ?? []).map((item) => item.recommender_business_id).filter(Boolean))];
  const { data: recommenderBusinesses } = recommenderIds.length
    ? await supabase.from("businesses").select("id,name,logo_url").in("id", recommenderIds)
    : { data: [] as { id: string; name: string; logo_url: string | null }[] };
  const recommenderById = new Map((recommenderBusinesses ?? []).map((item) => [item.id, item]));
  const recommendationItems = (recommendations ?? []).map((item) => ({
    issuer: recommenderById.get(item.recommender_business_id)?.name ?? "Empresa recomendante",
    issuer_logo_url: recommenderById.get(item.recommender_business_id)?.logo_url ?? null,
    text: item.approved_text,
    version: item.approved_version,
  }));
  const snapshot = {
    business_name: business.name,
    description: business.description,
    category: category?.name ?? null,
    location: business.location,
    contacts: { phone: business.phone, email: business.email, website: business.website },
    trust_statuses: (tags ?? []).map((item) => item.tag_key),
    recommendations: recommendationItems,
    updated_at: new Date().toISOString(),
    public_url: new URL("/empresas/" + business.slug, siteUrl).toString(),
    logo_url: business.logo_url,
    cover_url: business.cover_url,
  };

  const token = randomBytes(32).toString("hex");
  const { data: shareId, error } = await supabase.rpc("create_business_capability_profile_share", {
    p_business_id: businessId,
    p_token_hash: tokenHash(token),
    p_snapshot: snapshot,
    p_expires_at: null,
  });
  if (error || !shareId) return { error: "Não foi possível criar o perfil partilhável." };
  revalidatePath("/dashboard/empresas/" + businessId);
  return { success: true as const, shareId, shareUrl: new URL("/perfil-capacidade/" + token, siteUrl).toString() };
}

export async function revokeBusinessCapabilityProfileShare(formData: FormData) {
  const { supabase } = await requireNormalAccount();
  const shareId = String(formData.get("shareId") || "").trim();
  if (!UUID.test(shareId)) return { error: "Ligação de partilha inválida." };
  const { error } = await supabase.rpc("revoke_business_capability_profile_share", { p_share_id: shareId });
  if (error) return { error: "Não foi possível revogar a ligação de partilha." };
  revalidatePath("/dashboard/empresas");
  return { success: true as const };
}
