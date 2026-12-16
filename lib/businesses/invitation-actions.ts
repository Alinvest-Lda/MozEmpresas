"use server";

import { createHash, randomBytes } from "crypto";
import { headers } from "next/headers";
import { revalidatePath } from "next/cache";
import { z } from "zod";
import { requireNormalAccount } from "@/lib/auth/access";

const schema = z.object({
  businessId: z.string().uuid(),
  email: z.string().trim().email(),
  role: z.enum(["admin", "operator", "member", "viewer"]),
});

export async function inviteBusinessMember(
  _state: { error?: string; success?: boolean; invitePath?: string },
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
  const baseUrl = process.env.NEXT_PUBLIC_SITE_URL || requestHeaders.get("origin");
  const invitePath = "/convites/" + token;
  return {
    success: true,
    invitePath: baseUrl ? new URL(invitePath, baseUrl).toString() : invitePath,
  };
}
