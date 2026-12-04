"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { getSuperAdminContext } from "@/lib/auth/super-admin";

const schema = z.object({
  failureId: z.string().uuid(),
  note: z.string().trim().min(8).max(500),
});

export async function acknowledgeNotificationDeliveryFailure(formData: FormData): Promise<void> {
  const parsed = schema.safeParse({
    failureId: String(formData.get("failure_id") || ""),
    note: String(formData.get("note") || ""),
  });
  if (!parsed.success) redirect("/dashboard/admin/notificacoes-falhadas?result=error");
  const { supabase, authorized } = await getSuperAdminContext();
  if (!authorized) redirect("/login?next=/dashboard/admin/notificacoes-falhadas");
  const { error } = await supabase.rpc("admin_acknowledge_notification_delivery_failure", {
    p_failure_id: parsed.data.failureId,
    p_note: parsed.data.note,
  });
  if (error) redirect("/dashboard/admin/notificacoes-falhadas?result=stale");
  revalidatePath("/dashboard/admin/notificacoes-falhadas");
  redirect("/dashboard/admin/notificacoes-falhadas?result=success");
}
