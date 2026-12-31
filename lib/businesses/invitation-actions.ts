"use server";

import { createHash, randomBytes } from "crypto";
import { headers } from "next/headers";
import { revalidatePath } from "next/cache";
import { z } from "zod";
import { requireNormalAccount } from "@/lib/auth/access";
import { isEmailConfigured, sendTransactionalEmail } from "@/lib/email/resend";
import { getSiteUrl } from "@/lib/security/site-url";

const schema = z.object({
  businessId: z.string().uuid(),
  email: z.string().trim().email(),
  role: z.enum(["admin", "operator", "member", "viewer"]),
});

export async function inviteBusinessMember(
  _state: { error?: string; success?: boolean; invitePath?: string; warning?: string; emailed?: boolean },
  formData: FormData,
) {
  const parsed = schema.safeParse({
    businessId: formData.get("businessId"),
    email: formData.get("email"),
    role: formData.get("role"),
  });
  if (!parsed.success) return { error: "Dados do convite inválidos." };

  const context = await requireNormalAccount();
  if (!context.user) return { error: "Sessão expirada." };

  const normalizedEmail = parsed.data.email.toLowerCase();
  const token = randomBytes(32).toString("hex");
  const tokenHash = createHash("sha256").update(token).digest("hex");

  const { error } = await context.supabase.rpc("create_business_invitation", {
    p_business_id: parsed.data.businessId,
    p_email: normalizedEmail,
    p_role: parsed.data.role,
    p_token_hash: tokenHash,
  });

  if (error) {
    if (error.message.includes("BUSINESS_INVITATION_ALREADY_PENDING")) {
      return { error: "Já existe um convite pendente para este email nesta empresa." };
    }
    if (error.message.includes("FORBIDDEN")) {
      return { error: "Não tem permissões para convidar membros nesta empresa." };
    }
    if (error.message.includes("BUSINESS_NOT_AVAILABLE")) {
      return { error: "A empresa não está disponível para receber convites." };
    }
    return { error: "Não foi possível criar o convite." };
  }

  revalidatePath("/dashboard/acessos");
  const requestHeaders = await headers();
  let inviteUrl: string | null = null;
  try {
    inviteUrl = new URL("/convites/" + token, getSiteUrl(requestHeaders.get("origin"))).toString();
  } catch {
    inviteUrl = null;
  }
  const invitePath = inviteUrl ?? "/convites/" + token;

  // The invitation is valid with or without email: the link is always returned as a fallback.
  if (!inviteUrl || !isEmailConfigured()) return { success: true, invitePath };
  const { data: business } = await context.supabase.from("businesses").select("name").eq("id", parsed.data.businessId).maybeSingle();
  try {
    await sendTransactionalEmail({
      to: normalizedEmail,
      subject: `Convite para gerir ${business?.name ?? "uma empresa"} no MozEmpresas`,
      body: `Recebeu um convite para colaborar em ${business?.name ?? "uma empresa"} no MozEmpresas.\n\nEntre ou crie conta com este endereço de email para aceitar. Se não esperava este convite, ignore a mensagem.`,
      action: { label: "Aceitar convite", url: inviteUrl },
      idempotencyKey: "business-invite-" + tokenHash,
    });
    return { success: true, invitePath, emailed: true };
  } catch {
    return { success: true, invitePath, warning: "O email não foi enviado. Partilhe o link com a pessoa convidada." };
  }
}
