"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { buildCataloguePayload, isCatalogueKind } from "@/lib/admin/catalogue";
import { getPlatformPermissionContext } from "@/lib/auth/platform-permissions";

export async function saveCatalogueItem(formData: FormData): Promise<void> {
  const kind = String(formData.get("kind") ?? "");
  if (!isCatalogueKind(kind)) redirect("/dashboard/admin");
  const page = kind === "CATEGORY" ? "/dashboard/admin/categorias?" : `/dashboard/admin/catalogo?tipo=${kind}&`;
  const id = String(formData.get("id") ?? "") || null;
  const reason = String(formData.get("reason") ?? "").trim();
  const payload = buildCataloguePayload(formData);
  if (!payload || (id && !z.string().uuid().safeParse(id).success) || reason.length < 8 || reason.length > 500) redirect(page + "result=invalid");

  const { supabase, authorized } = await getPlatformPermissionContext(kind === "CATEGORY" ? "businesses.manage" : "commercial.manage");
  if (!authorized) redirect("/dashboard/admin");
  const { error } = await supabase.rpc("admin_save_catalogue_item", { p_kind: kind, p_id: id, p_data: payload, p_reason: reason });
  if (error) {
    const code = error.code === "23505" ? "duplicate"
      : error.message.includes("UNCHANGED") ? "unchanged"
      : error.message.includes("INVALID_CATALOGUE_CODE") ? "code"
      : error.message.includes("PRICE") ? "price"
      : error.message.includes("IMMUTABLE") ? "place"
      : /INVALID|check constraint/.test(error.message) ? "invalid" : "error";
    redirect(page + "result=" + code);
  }
  for (const path of ["/dashboard/admin/catalogo", "/dashboard/admin/categorias", "/dashboard/servicos", "/dashboard/publicidade", "/dashboard/monetizacao", "/empresas", "/marketplace"]) revalidatePath(path);
  redirect(page + "result=success");
}
