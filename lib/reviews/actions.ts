"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { requireNormalAccount } from "@/lib/auth/access";
import { getPlatformPermissionContext } from "@/lib/auth/platform-permissions";

export async function submitBusinessReview(formData: FormData): Promise<void> {
  const context = await requireNormalAccount();
  const parsed = z.object({
    orderId: z.string().uuid(), businessId: z.string().uuid(),
    rating: z.coerce.number().int().min(1).max(5), body: z.string().trim().max(2000),
  }).safeParse({ orderId: formData.get("order_id"), businessId: formData.get("business_id"), rating: formData.get("rating"), body: formData.get("body") ?? "" });
  if (!parsed.success) redirect("/dashboard/marketplace?tab=comprar");
  const { orderId, businessId, rating, body } = parsed.data;
  const { error } = await context.supabase.rpc("submit_business_review", { p_order_id: orderId, p_business_id: businessId, p_rating: rating, p_body: body || null });
  const page = "/dashboard/marketplace/pedidos/" + orderId;
  if (error) redirect(page + "?avaliacao=" + (error.message.includes("COMPLETED_ORDER") ? "indisponivel" : "erro"));
  revalidatePath(page);
  revalidatePath("/empresas", "layout");
  redirect(page + "?avaliacao=registada");
}

export async function moderateReview(formData: FormData): Promise<void> {
  const page = "/dashboard/admin/avaliacoes";
  const parsed = z.object({ id: z.string().uuid(), hidden: z.enum(["true", "false"]), reason: z.string().trim().min(8).max(500) })
    .safeParse({ id: formData.get("review_id"), hidden: formData.get("hidden"), reason: formData.get("reason") });
  if (!parsed.success) redirect(page + "?result=invalid");
  const { supabase, authorized } = await getPlatformPermissionContext("content.manage");
  if (!authorized) redirect("/dashboard/admin");
  const { error } = await supabase.rpc("admin_set_review_visibility", { p_review_id: parsed.data.id, p_hidden: parsed.data.hidden === "true", p_reason: parsed.data.reason });
  if (error) redirect(page + "?result=error");
  revalidatePath(page);
  revalidatePath("/empresas", "layout");
  redirect(page + "?result=success");
}
