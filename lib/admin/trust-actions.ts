"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { getPlatformPermissionContext } from "@/lib/auth/platform-permissions";
import { isTrustKind, isUuid, trustErrorCode } from "@/lib/businesses/trust";

const page = "/dashboard/admin/confianca";
const text = (formData: FormData, name: string) => { const value = formData.get(name); return typeof value === "string" ? value.trim() : ""; };

export async function decideTrustRequest(formData: FormData): Promise<void> {
  const id = text(formData, "requestId");
  if (!isUuid(id)) redirect(page);
  const { supabase, authorized } = await getPlatformPermissionContext("trust.review");
  if (!authorized) redirect("/dashboard/admin");
  const validUntil = text(formData, "validUntil");
  const { error } = await supabase.rpc("admin_decide_business_trust_request", {
    p_request_id: id, p_action: text(formData, "action"), p_reason: text(formData, "reason"),
    p_valid_until: /^\d{4}-\d{2}-\d{2}$/.test(validUntil) ? validUntil : null,
  });
  for (const path of [page, `${page}/${id}`, "/dashboard/confianca", `/dashboard/confianca/${id}`, "/empresas"]) revalidatePath(path);
  redirect(`${page}/${id}?${error ? "erro=" + trustErrorCode(error.message) : "ok=1"}`);
}

export async function saveTrustItem(formData: FormData): Promise<void> {
  const id = text(formData, "requestId");
  const itemId = text(formData, "itemId");
  if (!isUuid(id) || (itemId && !isUuid(itemId))) redirect(page);
  const { supabase, authorized } = await getPlatformPermissionContext("trust.review");
  if (!authorized) redirect("/dashboard/admin");
  const { error } = await supabase.rpc("admin_save_business_trust_item", {
    p_request_id: id, p_item_id: itemId || null, p_label: text(formData, "label"), p_not_applicable: text(formData, "notApplicable") === "true",
  });
  revalidatePath(`${page}/${id}`);
  redirect(`${page}/${id}?${error ? "erro=" + trustErrorCode(error.message) : "ok=1"}`);
}

export async function saveTrustSetting(formData: FormData): Promise<void> {
  const target = page + "/definicoes?";
  const kind = text(formData, "kind");
  const serviceId = text(formData, "serviceId");
  const days = text(formData, "validityDays");
  if (!isTrustKind(kind) || (serviceId && !isUuid(serviceId)) || (days && !/^\d{1,4}$/.test(days))) redirect(target + "erro=INVALID_TRUST_SETTING");
  const { supabase, authorized } = await getPlatformPermissionContext("commercial.manage");
  if (!authorized) redirect("/dashboard/admin");
  const { error } = await supabase.rpc("admin_save_business_trust_setting", {
    p_kind: kind, p_service_id: serviceId || null, p_checklist: text(formData, "checklist").split(/\r?\n/).map((item) => item.trim()).filter(Boolean),
    p_validity_days: days ? Number(days) : null, p_reason: text(formData, "reason"),
  });
  revalidatePath(page + "/definicoes"); revalidatePath("/dashboard/confianca"); revalidatePath("/dashboard/servicos");
  redirect(target + (error ? "erro=" + trustErrorCode(error.message) : "ok=1"));
}

export async function setServiceConfigurationFlag(formData: FormData): Promise<void> {
  const target = page + "/definicoes?";
  const serviceId = text(formData, "serviceId");
  if (!isUuid(serviceId)) redirect(target + "erro=ERROR");
  const { supabase, authorized } = await getPlatformPermissionContext("commercial.manage");
  if (!authorized) redirect("/dashboard/admin");
  const { error } = await supabase.rpc("admin_set_service_configuration_flag", {
    p_service_id: serviceId, p_is_configuration: text(formData, "isConfiguration") === "true", p_reason: text(formData, "reason"),
  });
  revalidatePath(page + "/definicoes"); revalidatePath("/dashboard/servicos");
  redirect(target + (error ? "erro=" + (error.message.includes("INVALID_SERVICE") ? "INVALID_TRUST_SETTING" : trustErrorCode(error.message)) : "ok=1"));
}
