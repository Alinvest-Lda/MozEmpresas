import "server-only";

import { isEmailConfigured, sendTransactionalEmail } from "@/lib/email/resend";
import { getSiteUrl } from "@/lib/security/site-url";
import { createServiceRoleClient } from "@/lib/supabase/service-role";

type QueuedEmail = { notification_id: string; email: string | null; title: string; body: string | null; notification_type: string };
export type DeliveryResult = { configured: boolean; sent: number; failed: number };

/** Sends one batch. The queue decides what is due, so parallel runs never send twice. */
export async function deliverNotificationEmails(limit = 25): Promise<DeliveryResult> {
  if (!isEmailConfigured()) return { configured: false, sent: 0, failed: 0 };
  const client = createServiceRoleClient();
  const { data, error } = await client.rpc("claim_notification_emails", { p_limit: limit });
  if (error) throw new Error("NOTIFICATION_EMAIL_QUEUE_UNAVAILABLE");
  const origin = getSiteUrl();
  let sent = 0;
  let failed = 0;
  // In sequence: the provider limits requests per second.
  for (const item of (data ?? []) as QueuedEmail[]) {
    let problem: string | null = null;
    try {
      if (!item.email) throw new Error("RECIPIENT_WITHOUT_EMAIL");
      await sendTransactionalEmail({
        to: item.email,
        subject: item.title,
        body: `${item.body || item.title}\n\nPode escolher se recebe estes avisos por email em Conta e segurança.`,
        action: { label: "Abrir no MozEmpresas", url: new URL("/dashboard/notificacoes", origin).toString() },
        idempotencyKey: `notification-${item.notification_id}`,
      });
      sent += 1;
    } catch (cause) {
      problem = cause instanceof Error && /^[A-Z_]{3,60}$/.test(cause.message) ? cause.message : "DELIVERY_FAILED";
      failed += 1;
    }
    await client.rpc("finish_notification_email", { p_notification_id: item.notification_id, p_sent: problem === null, p_error: problem });
  }
  return { configured: true, sent, failed };
}
