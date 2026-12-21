"use server";

import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import { z } from "zod";
import { createClient } from "@/lib/supabase/server";
import { safeInternalRedirect } from "@/lib/security/redirect";
import { getSiteUrl } from "@/lib/security/site-url";
import { isStrongPassword, PASSWORD_POLICY_MESSAGE } from "@/lib/security/password";
import { checkPasswordExposure, PASSWORD_CHECK_UNAVAILABLE_MESSAGE, PASSWORD_COMPROMISED_MESSAGE } from "@/lib/security/password-breach";

const credentialsSchema = z.object({
  email: z.string().trim().email(),
  password: z.string().min(8).max(128),
});
const registrationSchema = credentialsSchema.extend({
  password: z.string().refine(isStrongPassword, PASSWORD_POLICY_MESSAGE),
  fullName: z.string().trim().min(2).max(120),
});
export type AuthState = { error?: string };

async function createProfile(userId: string, fullName: string) {
  const supabase = await createClient();
  const { error } = await supabase.from("profiles").upsert(
    { id: userId, full_name: fullName },
    { onConflict: "id" }
  );
  return !error;
}

function safeNext(value: FormDataEntryValue | null): string | null {
  return safeInternalRedirect(value);

}

function isPartnerPath(path: string | null): boolean {
  return Boolean(path && (path === "/parceiro" || path.startsWith("/parceiro/")));
}

export async function signIn(_state: AuthState, formData: FormData): Promise<AuthState> {
  const parsed = credentialsSchema.safeParse({
    email: formData.get("email"),
    password: formData.get("password"),
  });
  const requestedNext = safeNext(formData.get("next"));

  if (!parsed.success) {
    return { error: "Indique um email válido e uma password com pelo menos 8 caracteres." };
  }

  let supabase;
  try {
    supabase = await createClient();
  } catch {
    return { error: "O serviço de autenticação está temporariamente indisponível. Verifique a configuração do deployment." };
  }

  const { data, error } = await supabase.auth.signInWithPassword({
    email: parsed.data.email,
    password: parsed.data.password,
  });

  if (error) {
    if (error.message.toLowerCase().includes("email not confirmed")) {
      return { error: "Confirme primeiro o email da sua conta. Depois volte a entrar." };
    }
    return { error: "Não foi possível iniciar sessão. Verifique o email e a password." };
  }

  let profile: { full_name: string; user_type: string; account_status?: string | null } | null = null;

  if (!data.user) {
    await supabase.auth.signOut();
    return { error: "Não foi possível validar a conta. Tente novamente." };
  }

  const { data: existingProfile, error: profileReadError } = await supabase
    .from("profiles")
    .select("full_name,user_type,account_status")
    .eq("id", data.user.id)
    .maybeSingle();

  if (profileReadError) {
    await supabase.auth.signOut();
    return { error: "Não foi possível verificar o estado da conta. Tente novamente mais tarde." };
  }

  profile = existingProfile;
  if (!profile) {
    const created = await createProfile(
      data.user.id,
      data.user.user_metadata?.full_name ||
        data.user.email?.split("@")[0] ||
        "Utilizador"
    );
    if (!created) {
      await supabase.auth.signOut();
      return { error: "Não foi possível preparar o perfil da conta. Contacte o suporte." };
    }

    const { data: refreshedProfile, error: refreshError } = await supabase
      .from("profiles")
      .select("full_name,user_type,account_status")
      .eq("id", data.user.id)
      .maybeSingle();
    if (refreshError || !refreshedProfile) {
      await supabase.auth.signOut();
      return { error: "Não foi possível verificar o estado da conta. Contacte o suporte." };
    }
    profile = refreshedProfile;
  }

  if (profile.account_status === "INACTIVE") {
    redirect("/conta/estado?inactive=1");
  }

  if (profile.account_status && profile.account_status !== "ACTIVE") {
    await supabase.auth.signOut();
    return { error: "Esta conta tem um pedido de eliminação ou um estado que exige revisão do suporte." };
  }

  let partner = false;
  try {
    const { data: partnerResult } = await supabase.rpc("is_partner_account");
    partner = partnerResult === true;
  } catch {
    partner = false;
  }

  const { data: platformMember, error: platformMemberError } = await supabase
    .from("platform_members")
    .select("role,active")
    .eq("user_id", data.user.id)
    .maybeSingle();

  if (platformMemberError) {
    await supabase.auth.signOut();
    return { error: "Não foi possível validar as permissões da plataforma. Tente novamente." };
  }

  const isSuperAdmin = platformMember?.active === true && platformMember.role === "super_admin";
  const target: string = isSuperAdmin
    ? (requestedNext && (requestedNext === "/dashboard/admin" || requestedNext.startsWith("/dashboard/admin/") || requestedNext === "/admin/parceiros") ? requestedNext : "/dashboard/admin")
    : partner
      ? (isPartnerPath(requestedNext) && requestedNext ? requestedNext : "/parceiro")
      : (isPartnerPath(requestedNext) ? "/dashboard" : requestedNext || "/dashboard");

  redirect(target);
}

export async function signUp(_state: AuthState, formData: FormData): Promise<AuthState> {
  const parsed = registrationSchema.safeParse({
    fullName: formData.get("fullName"),
    email: formData.get("email"),
    password: formData.get("password"),
  });

  if (!parsed.success) {
    return { error: `Preencha o nome, um email válido e uma password válida. ${PASSWORD_POLICY_MESSAGE}` };
  }

  const exposure = await checkPasswordExposure(parsed.data.password);
  if (exposure.status === "compromised") return { error: PASSWORD_COMPROMISED_MESSAGE };
  if (exposure.status === "unavailable") return { error: PASSWORD_CHECK_UNAVAILABLE_MESSAGE };

  let supabase;
  try {
    supabase = await createClient();
  } catch {
    return { error: "O serviço de autenticação está temporariamente indisponível. Verifique a configuração do deployment." };
  }

  const siteUrl = getSiteUrl();

  const { data, error } = await supabase.auth.signUp({
    email: parsed.data.email,
    password: parsed.data.password,
    options: {
      emailRedirectTo: `${siteUrl}/auth/confirm`,
      data: { full_name: parsed.data.fullName },
    },
  });

  if (error) {
    const message = error.message.toLowerCase();
    if (message.includes("signup") && message.includes("disabled")) {
      return { error: "O registo de novos utilizadores está desactivado no projecto de autenticação." };
    }
    if (message.includes("redirect")) {
      return { error: "O endereço de confirmação do email ainda não está autorizado no projecto de autenticação." };
    }
    return { error: "Não foi possível criar a conta. Verifique o email e tente novamente." };
  }

  if (data.session && data.user) {
    const created = await createProfile(data.user.id, parsed.data.fullName);
    if (!created) {
      await supabase.auth.signOut();
      return { error: "A conta foi criada, mas não foi possível preparar o perfil. Contacte o suporte antes de tentar entrar." };
    }
    redirect("/dashboard");
  }

  redirect("/login?registered=1");
}

export async function signOut() {
  try {
    const supabase = await createClient();
    await supabase.auth.signOut();
  } catch {}
  revalidatePath("/", "layout");
  redirect("/");
}
