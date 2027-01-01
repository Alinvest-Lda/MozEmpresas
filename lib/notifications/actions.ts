"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { getSuperAdminContext } from "@/lib/auth/super-admin";
import { isEmailConfigured } from "@/lib/email/resend";
import { getSiteUrl } from "@/lib/security/site-url";
import { createServiceRoleClient } from "@/lib/supabase/service-role";
import { createClient } from "@/lib/supabase/server";

const notificationIdSchema = z.string().uuid();

export async function markNotificationRead(formData: FormData): Promise<void> {
  const parsedId = notificationIdSchema.safeParse(String(formData.get("notificationId") || "").trim());
  if (!parsedId.success) return;

  const supabase = await createClient();
  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError || !user) return;

  const { error } = await supabase
    .from("notifications")
    .update({ read_at: new Date().toISOString() })
    .eq("id", parsedId.data)
    .eq("user_id", user.id)
    .is("read_at", null);

  if (error) return;
  revalidatePath("/dashboard/notificacoes");
  revalidatePath("/dashboard");
}

export async function markAllNotificationsRead(): Promise<void> {
  const supabase = await createClient();
  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError || !user) return;

  const { error } = await supabase
    .from("notifications")
    .update({ read_at: new Date().toISOString() })
    .eq("user_id", user.id)
    .is("read_at", null);

  if (error) return;
  revalidatePath("/dashboard/notificacoes");
  revalidatePath("/dashboard");
}

export async function setNotificationEmails(formData: FormData): Promise<void> {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  const { error } = await supabase.from("notification_preferences").upsert(
    { user_id: user.id, email_enabled: formData.get("enabled") === "1", updated_at: new Date().toISOString() },
    { onConflict: "user_id" },
  );
  redirect(`/dashboard/conta?avisos=${error ? "erro" : "guardado"}`);
}

/** Gives the database the address and token it uses to start each delivery. */
export async function activateNotificationEmails(): Promise<void> {
  const page = "/dashboard/admin/notificacoes?emails=";
  const { authorized } = await getSuperAdminContext();
  if (!authorized) redirect("/dashboard/admin");
  const token = process.env.CRON_SECRET;
  if (!isEmailConfigured() || !token || token.length < 24) redirect(page + "configurar");
  const { error } = await createServiceRoleClient().rpc("configure_notification_email_dispatch", {
    p_endpoint: new URL("/api/notificacoes/emails", getSiteUrl()).toString(),
    p_token: token,
  });
  redirect(page + (error ? "erro" : "activo"));
}

export async function retryNotificationEmails(): Promise<void> {
  const { supabase, authorized } = await getSuperAdminContext();
  if (!authorized) redirect("/dashboard/admin");
  const { error } = await supabase.rpc("admin_retry_notification_emails");
  redirect("/dashboard/admin/notificacoes?emails=" + (error ? "erro" : "repetir"));
}
