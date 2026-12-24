"use server";

import { createHash, randomBytes } from "crypto";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { z } from "zod";
import { createClient } from "@/lib/supabase/server";
import { createServiceRoleClient } from "@/lib/supabase/service-role";
import { getSuperAdminContext, requireSuperAdmin } from "@/lib/auth/super-admin";
import { getSiteUrl } from "@/lib/security/site-url";
import { isStrongPassword, PASSWORD_POLICY_MESSAGE } from "@/lib/security/password";

export type PartnerAccessState = { error?: string };

function hashToken(token: string) {
  return createHash("sha256").update(token).digest("hex");
}

const accessSchema = z.object({
  email: z.string().trim().email(),
  expiresInDays: z.coerce.number().int().min(1).max(30),
  accountId: z.string().uuid().optional().or(z.literal("")),
});

export async function createPartnerAccess(_formData: FormData): Promise<void> {
  await requireSuperAdmin();
  redirect("/dashboard/admin/parceiros/gestao?error=portal-retired");
  const parsed = accessSchema.safeParse({
    email: formData.get("email"),
    expiresInDays: formData.get("expiresInDays") || 7,
    accountId: String(formData.get("accountId") || ""),
  });
  if (!parsed.success) redirect("/dashboard/admin/parceiros?error=validation");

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
    if (error.message.includes("FORBIDDEN")) redirect("/dashboard/admin/parceiros?error=forbidden");
    if (error.message.includes("PARTNER_PORTAL_DISABLED_OR_UNAVAILABLE")) redirect("/dashboard/admin/parceiros?error=portal-disabled");
    redirect("/dashboard/admin/parceiros?error=create");
  }

  const inviteUrl = `${getSiteUrl()}/parceiro-acesso/ativar?token=${token}`;
  const cookieStore = await cookies();
  cookieStore.set("partner_access_invite", inviteUrl, { httpOnly: true, secure: process.env.NODE_ENV === "production", sameSite: "strict", path: "/dashboard/admin/parceiros", maxAge: 120 });
  redirect("/dashboard/admin/parceiros?created=1");
}

const activationSchema = z.object({
  token: z.string().min(32),
  fullName: z.string().trim().min(2).max(120),
  password: z.string().refine(isStrongPassword, PASSWORD_POLICY_MESSAGE),
});

export async function activatePartnerAccess(_state: PartnerAccessState, _formData: FormData): Promise<PartnerAccessState> {
  return { error: "A activação de contas externas de parceiros foi descontinuada. A gestão é feita internamente pelo MozEmpresas." };
  /* Retained temporarily for historical migration traceability; unreachable after portal retirement.
  const parsed = activationSchema.safeParse({
    token: formData.get("token"),
    fullName: formData.get("fullName"),
    password: formData.get("password"),
  });
  if (!parsed.success) return { error: `Preencha o nome e uma password válida. ${PASSWORD_POLICY_MESSAGE}` };

  const serviceSupabase = createServiceRoleClient();
  const { data: grant } = await serviceSupabase.rpc("partner_access_validate", {
    p_token_hash: hashToken(parsed.data.token),
  });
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
  */
}