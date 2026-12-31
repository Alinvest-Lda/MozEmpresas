"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { getPlatformPermissionContext } from "@/lib/auth/platform-permissions";
import { isEmailConfigured, sendTransactionalEmail } from "@/lib/email/resend";

const page = "/dashboard/admin/contactos";
const back = (id: string, result: string) => `${page}?mensagem=${id}&result=${result}`;

export async function updateContactMessage(formData: FormData): Promise<void> {
  const parsed = z.object({
    id: z.string().uuid(),
    status: z.enum(["NEW", "IN_PROGRESS", "ANSWERED", "ARCHIVED"]),
    note: z.string().trim().max(5000),
  }).safeParse({ id: formData.get("message_id"), status: formData.get("status"), note: formData.get("note") ?? "" });
  if (!parsed.success) redirect(page + "?result=error");
  const { supabase, authorized } = await getPlatformPermissionContext("support.manage");
  if (!authorized) redirect("/login?next=" + page);
  const { id, status, note } = parsed.data;
  const { error } = await supabase.rpc("admin_handle_contact_message", {
    p_message_id: id, p_event_type: note ? "NOTE" : "STATUS_CHANGED", p_new_status: status, p_body: note || null,
  });
  if (error) redirect(back(id, error.message.includes("UNCHANGED") ? "unchanged" : "error"));
  revalidatePath(page);
  redirect(back(id, "success"));
}

/** Sends the reply first and records it only once the provider has accepted it. */
export async function replyToContactMessage(formData: FormData): Promise<void> {
  const parsed = z.object({
    id: z.string().uuid(),
    replyKey: z.string().uuid(),
    body: z.string().trim().min(2).max(5000),
  }).safeParse({ id: formData.get("message_id"), replyKey: formData.get("reply_key"), body: formData.get("body") });
  if (!parsed.success) redirect(page + "?result=error");
  const { supabase, authorized } = await getPlatformPermissionContext("support.manage");
  if (!authorized) redirect("/login?next=" + page);
  const { id, replyKey, body } = parsed.data;
  if (!isEmailConfigured()) redirect(back(id, "email-config"));

  const { data: message, error: lookupError } = await supabase.from("contact_messages").select("id,name,email,subject").eq("id", id).maybeSingle();
  if (lookupError || !message) redirect(page + "?result=error");
  let sent = false;
  try {
    await sendTransactionalEmail({
      to: message.email,
      subject: "Re: " + message.subject,
      body: `Olá ${message.name},\n\n${body}`,
      idempotencyKey: `contact-reply-${id}-${replyKey}`,
    });
    sent = true;
  } catch {
    sent = false;
  }
  if (!sent) redirect(back(id, "email-failed"));
  const { error } = await supabase.rpc("admin_handle_contact_message", {
    p_message_id: id, p_event_type: "REPLIED", p_new_status: "ANSWERED", p_body: body,
  });
  if (error) redirect(back(id, "email-unrecorded"));
  revalidatePath(page);
  redirect(back(id, "replied"));
}
