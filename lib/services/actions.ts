"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { requireNormalAccount } from "@/lib/auth/access";
import { getSuperAdminContext } from "@/lib/auth/super-admin";
import { canManageBusiness } from "@/lib/businesses/permissions";
import { parseServiceRequestInput, parseServiceRequestUpdateInput } from "@/lib/services/validation";

export async function requestPlatformService(formData: FormData) {
  const parsed = parseServiceRequestInput({
    serviceId: formData.get("serviceId"),
    businessId: formData.get("businessId") || "",
    notes: formData.get("notes") || undefined,
  });
  if (!parsed.success) return { error: "Verifique os dados do pedido." };

  const context = await requireNormalAccount();
  if (!context.user) return { error: "Inicie sessão para solicitar este serviço." };
  const supabase = context.supabase;
  const user = context.user;

  if (parsed.data.businessId && !(await canManageBusiness(supabase, user.id, parsed.data.businessId))) {
    return { error: "Não tem autorização para solicitar o serviço em nome desta empresa." };
  }

  const { data: service, error: serviceError } = await supabase
    .from("platform_services")
    .select("id")
    .eq("id", parsed.data.serviceId)
    .eq("active", true)
    .maybeSingle();
  if (serviceError || !service) return { error: "Este serviço já não está disponível para pedidos." };

  const { error } = await supabase.from("service_requests").insert({
    service_id: parsed.data.serviceId,
    requester_user_id: user.id,
    requester_business_id: parsed.data.businessId || null,
    notes: parsed.data.notes || null,
  });
  if (error) return { error: "Não foi possível registar o pedido. Tente novamente." };

  revalidatePath("/dashboard/servicos");
  revalidatePath("/dashboard/admin");
  return { success: true };
}

export async function updatePlatformServiceRequest(formData: FormData) {
  const parsed = parseServiceRequestUpdateInput({
    requestId: formData.get("requestId"),
    status: formData.get("status"),
    requestedPrice: formData.get("requestedPrice"),
  });
  if (!parsed.success) {
    return { error: parsed.error === "INVALID_PRICE" ? "O valor proposto é inválido." : "Pedido ou estado inválido." };
  }
  const { requestId, status, requestedPrice } = parsed.data;

  const { supabase, authorized, user } = await getSuperAdminContext();
  if (!authorized || !user) return { error: "Sem autorização para gerir pedidos." };

  const reason = String(formData.get("reason") || "").trim();
  if (reason.length < 8 || reason.length > 500) return { error: "A justificação deve ter entre 8 e 500 caracteres." };
  const completionSummary = String(formData.get("completionSummary") || "").trim();
  const quoteExpiryInput = status === "QUOTED" ? String(formData.get("quoteExpiresAt") || "").trim() : "";
  const quoteExpiresAt = quoteExpiryInput ? new Date(`${quoteExpiryInput}:00+02:00`) : null;
  if (quoteExpiryInput && (!quoteExpiresAt || Number.isNaN(quoteExpiresAt.getTime()) || quoteExpiresAt.getTime() <= Date.now())) {
    return { error: "O prazo de aceitação deve ser uma data futura válida." };
  }
  const { error } = status === "COMPLETED"
    ? await supabase.rpc("admin_complete_service_request", {
        p_request_id: requestId,
        p_summary: completionSummary,
        p_reason: reason,
      })
    : await supabase.rpc("admin_update_service_request", {
        p_request_id: requestId,
        p_status: status,
        p_requested_price: requestedPrice,
        p_reason: reason,
        p_quote_expires_at: status === "QUOTED" ? quoteExpiresAt?.toISOString() ?? null : null,
      });
  if (error) {
    return { error: error.message.includes("INVALID_SERVICE_REQUEST_TRANSITION")
      ? "Esta alteração não é permitida a partir do estado actual."
      : error.message.includes("SERVICE_REQUEST_QUOTE_LOCKED")
        ? "O orçamento fica bloqueado depois da aceitação do pedido."
        : error.message.includes("SERVICE_REQUEST_COMPLETION_SUMMARY_REQUIRED")
          ? "Registe um resumo da entrega com pelo menos 30 caracteres."
          : error.message.includes("SERVICE_REQUEST_NOT_ASSIGNEE")
            ? "Apenas o responsável atribuído pode executar ou concluir este pedido."
            : error.message.includes("SERVICE_REQUEST_ASSIGNEE_REQUIRED")
              ? "Atribua primeiro um responsável antes de iniciar a execução."
              : "Não foi possível actualizar o pedido. Reveja o estado e tente novamente." };
  }

  revalidatePath("/dashboard/admin");
  revalidatePath("/dashboard/servicos");
  return { success: true };
}

export async function respondToPlatformServiceRequest(formData: FormData) {
  const requestId = String(formData.get("requestId") || "").trim();
  const decision = String(formData.get("decision") || "").trim().toUpperCase();
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(requestId)
      || !["ACCEPT", "CANCEL"].includes(decision)) {
    return { error: "Pedido ou decisão inválida." };
  }

  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return { error: "Inicie sessão para responder ao pedido." };

  const { error } = await supabase.rpc("respond_to_service_request", {
    p_request_id: requestId,
    p_decision: decision,
  });
  if (error) {
    const message = error.message || "";
    return { error: message.includes("SERVICE_REQUEST_QUOTE_EXPIRED")
        ? "O prazo de aceitação desta proposta terminou. Solicite uma proposta actualizada."
        : message.includes("SERVICE_REQUEST_NOT_FOUND")
      ? "O pedido já não está disponível."
      : message.includes("SERVICE_REQUEST_QUOTE_REQUIRED")
        ? "A proposta ainda não tem um valor válido para aceitação."
        : message.includes("INVALID_SERVICE_REQUEST_DECISION")
          ? "Esta decisão já não é permitida no estado actual do pedido."
          : message.includes("SERVICE_REQUEST_NOT_REQUESTER")
            ? "Apenas o solicitante original pode responder a este pedido."
            : "Não foi possível actualizar o pedido. Actualize a página e tente novamente." };
  }

  revalidatePath("/dashboard/servicos");
  revalidatePath("/dashboard/admin");
  return { success: true as const, decision };
}

export async function assignPlatformServiceRequest(formData: FormData): Promise<void> {
  const requestId = String(formData.get("requestId") || "");
  const assigneeValue = String(formData.get("assigneeId") || "").trim();
  const reason = String(formData.get("assignmentReason") || "").trim();
  const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
  if (!uuidPattern.test(requestId) || (assigneeValue && !uuidPattern.test(assigneeValue))
    || reason.length < 8 || reason.length > 500) {
    redirect("/dashboard/admin?result=error&action=service");
  }

  const { supabase, authorized } = await getSuperAdminContext();
  if (!authorized) redirect("/dashboard/admin?result=error&action=service");

  const { error } = await supabase.rpc("admin_assign_service_request", {
    p_request_id: requestId,
    p_assignee_id: assigneeValue || null,
    p_reason: reason,
  });
  if (error) redirect("/dashboard/admin?result=error&action=service");
  revalidatePath("/dashboard/admin");
  revalidatePath("/dashboard/servicos");
  redirect("/dashboard/admin?result=success&action=service");
}
