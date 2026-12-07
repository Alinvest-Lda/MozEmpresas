"use server";

import { createHash, randomBytes } from "crypto";
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { z } from "zod";
import { createClient } from "@/lib/supabase/server";
import { getSuperAdminContext } from "@/lib/auth/super-admin";
import { createAdminClient, enforceRateLimit } from "@/lib/security/rate-limit";

export type PartnerAccessState = { error?: string };

function hashToken(token: string) {
  return createHash("sha256").update(token).digest("hex");
}

export async function requireSuperAdmin(nextPath = "/admin/parceiros") {
  const { user, authorized } = await getSuperAdminContext();
  if (!user) redirect(`/login?next=${encodeURIComponent(nextPath)}`);
  if (!authorized) redirect("/dashboard");
  return user;
}

const accessSchema = z.object({
  email: z.string().trim().email(),
  expiresInDays: z.coerce.number().int().min(1).max(30),
  accountId: z.string().uuid().optional().or(z.literal("")),
});

export async function createPartnerAccess(formData: FormData): Promise<void> {
  await requireSuperAdmin();
  const parsed = accessSchema.safeParse({
    email: formData.get("email"),
    expiresInDays: formData.get("expiresInDays") || 7,
    accountId: String(formData.get("accountId") || ""),
  });
  if (!parsed.success) redirect("/admin/parceiros?error=validation");

  const supabase = await createClient();
  const token = randomBytes(32).toString("hex");
  const expiresAt = new Date(Date.now() + parsed.data.expiresInDays * 86400000).toISOString();
  const { error } = await supabase.rpc("partner_access_create", {
    p_email: parsed.data.email,
    p_token_hash: hashToken(token),
    p_expires_at: expiresAt,
    p_account_id: parsed.data.accountId || null,
  });
  if (error) {
    if (error.message.includes("FORBIDDEN")) redirect("/admin/parceiros?error=forbidden");
    if (error.message.includes("PARTNER_PORTAL_DISABLED_OR_UNAVAILABLE")) redirect("/admin/parceiros?error=portal-disabled");
    redirect("/admin/parceiros?error=create");
  }

  const requestHeaders = await headers();
  const origin = requestHeaders.get("origin") || process.env.NEXT_PUBLIC_SITE_URL || "";
  const inviteUrl = `${origin}/parceiro-acesso/ativar?token=${token}`;
  redirect(`/admin/parceiros?created=1&access=${encodeURIComponent(inviteUrl)}`);
}

const activationSchema = z.object({
  token: z.string().min(32).max(256),
  fullName: z.string().trim().min(2).max(120),
  password: z.string().min(8),
});

export async function activatePartnerAccess(_state: PartnerAccessState, formData: FormData): Promise<PartnerAccessState> {
  const requestHeaders = await headers();
  const rate = await enforceRateLimit(
    new Request("https://mozempresas.invalid/parceiro-acesso/ativar", { headers: requestHeaders }),
    { scope: "partner-access-activate", limit: 10, windowSeconds: 60 },
  );
  if (!rate.allowed) {
    return { error: rate.unavailable
      ? "A protecção está temporariamente indisponível. Tente novamente mais tarde."
      : "Foram efectuadas demasiadas tentativas. Aguarde um minuto e tente novamente." };
  }

  const parsed = activationSchema.safeParse({
    token: formData.get("token"),
    fullName: formData.get("fullName"),
    password: formData.get("password"),
  });
  if (!parsed.success) return { error: "Preencha o nome e uma password com pelo menos 8 caracteres." };

  const admin = createAdminClient();
  if (!admin) return { error: "A activação está temporariamente indisponível. Contacte o Super Admin." };
  const { data: grant, error: validationError } = await admin.rpc("partner_access_validate", {
    p_token_hash: hashToken(parsed.data.token),
  });
  if (validationError) return { error: "Não foi possível validar este acesso. Tente novamente mais tarde." };
  const access = Array.isArray(grant) ? grant[0] : null;
  if (!access?.email) return { error: "Este acesso não é válido ou já expirou." };

  const supabase = await createClient();
  const { data, error } = await supabase.auth.signUp({
    email: access.email,
    password: parsed.data.password,
    options: { data: { full_name: parsed.data.fullName } },
  });
  if (error || !data.user) return { error: "Não foi possível activar este acesso. Se a conta já existir, contacte o Super Admin." };

  const { error: claimError } = await supabase.rpc("partner_access_claim", {
    p_token_hash: hashToken(parsed.data.token),
    p_user_id: data.user.id,
  });
  if (claimError) return { error: "A conta foi criada, mas o acesso dedicado não pôde ser concluído. Contacte o Super Admin." };

  if (data.session) redirect("/parceiro");
  redirect("/login?registered=1");
}
