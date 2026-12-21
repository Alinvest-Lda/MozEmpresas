"use server";

import { revalidatePath } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { redirect } from "next/navigation";
import { z } from "zod";
import { isSafeHref } from "@/lib/security/safe-href";
import { isStrongPassword, PASSWORD_POLICY_MESSAGE } from "@/lib/security/password";
import { checkPasswordExposure, PASSWORD_CHECK_UNAVAILABLE_MESSAGE, PASSWORD_COMPROMISED_MESSAGE } from "@/lib/security/password-breach";

const profileSchema = z.object({ fullName: z.string().trim().min(2).max(120), location: z.string().trim().max(160).optional(), website: z.string().trim().refine(value => !value || isSafeHref(value), "URL inválido.").optional().or(z.literal("")), bio: z.string().trim().max(1000).optional(), mpesaMsisdn: z.string().trim().optional().or(z.literal("")) });
const passwordSchema = z.object({ password: z.string().refine(isStrongPassword, PASSWORD_POLICY_MESSAGE), confirmPassword: z.string().refine(isStrongPassword, PASSWORD_POLICY_MESSAGE) });

export type AccountState = { error?: string; success?: string };

async function verifyActiveProfile(supabase: Awaited<ReturnType<typeof createClient>>, userId: string) {
  const { data: profile, error } = await supabase
    .from("profiles")
    .select("account_status")
    .eq("id", userId)
    .maybeSingle();

  if (error || !profile) {
    return { ok: false as const, message: "Não foi possível verificar o perfil e o estado da conta." };
  }
  if (profile.account_status && profile.account_status !== "ACTIVE") {
    return { ok: false as const, message: "A sua conta não está activa. Reactive-a antes de alterar o perfil ou a password." };
  }
  return { ok: true as const };
}

export async function updateProfile(_state: AccountState, formData: FormData): Promise<AccountState> {
  const parsed = profileSchema.safeParse({ fullName: formData.get("fullName"), location: formData.get("location") || "", website: formData.get("website") || "", bio: formData.get("bio") || "", mpesaMsisdn: formData.get("mpesaMsisdn") || "" });
  if (!parsed.success) return { error: "Verifique os dados do perfil." };
  const mpesaMsisdn = parsed.data.mpesaMsisdn || null;
  if (mpesaMsisdn && !/^2588[2-9][0-9]{7}$/.test(mpesaMsisdn)) {
    return { error: "Introduza um número M-Pesa moçambicano no formato 258XXXXXXXXX." };
  }
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const access = await verifyActiveProfile(supabase, user.id);
  if (!access.ok) return { error: access.message };

  const { error: paymentSettingsError } = await supabase.from("user_payment_settings")
    .upsert({ user_id: user.id, mpesa_msisdn: mpesaMsisdn }, { onConflict: "user_id" });
  if (paymentSettingsError) return { error: "Não foi possível guardar o número M-Pesa." };
  const { error } = await supabase.from("profiles").update({ full_name: parsed.data.fullName, location: parsed.data.location || null, website: parsed.data.website || null, bio: parsed.data.bio || null }).eq("id", user.id);
  if (error) return { error: "Não foi possível actualizar o perfil." };
  revalidatePath("/dashboard");
  revalidatePath("/dashboard/conta");
  return { success: "Dados pessoais actualizados." };
}

export async function updatePassword(_state: AccountState, formData: FormData): Promise<AccountState> {
  const parsed = passwordSchema.safeParse({ password: formData.get("password"), confirmPassword: formData.get("confirmPassword") });
  if (!parsed.success || parsed.data.password !== parsed.data.confirmPassword) return { error: `As passwords devem cumprir os requisitos de segurança e ser iguais. ${PASSWORD_POLICY_MESSAGE}` };
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const access = await verifyActiveProfile(supabase, user.id);
  if (!access.ok) return { error: access.message };

  const exposure = await checkPasswordExposure(parsed.data.password);
  if (exposure.status === "compromised") return { error: PASSWORD_COMPROMISED_MESSAGE };
  if (exposure.status === "unavailable") return { error: PASSWORD_CHECK_UNAVAILABLE_MESSAGE };

  const { error } = await supabase.auth.updateUser({ password: parsed.data.password });
  if (error) return { error: "Não foi possível alterar a password." };
  return { success: "Password actualizada com sucesso." };
}

export async function updateAccountStatus(_state: AccountState, formData: FormData): Promise<AccountState> {
  const status = String(formData.get("status") || "");
  if (!["INACTIVE", "DELETED"].includes(status)) return { error: "A reactivação de contas exige revisão do suporte." };
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  const { data: currentProfile, error: profileReadError } = await supabase.from("profiles").select("account_status").eq("id", user.id).maybeSingle();
  if (profileReadError) return { error: "Não foi possível verificar o estado actual da conta." };
  if (!currentProfile) return { error: "Não foi possível localizar o perfil da conta. Contacte o suporte." };
  if (currentProfile.account_status === "DELETED" && status !== "DELETED") {
    return { error: "A conta já tem um pedido de eliminação. Contacte o suporte para rever este estado." };
  }
  const { error } = await supabase.rpc("request_own_account_status", { p_status: status });
  if (error) return { error: "Não foi possível actualizar o estado da conta. Contacte o suporte se o problema persistir." };
  revalidatePath("/dashboard/conta");
  revalidatePath("/conta/estado");
  revalidatePath("/dashboard");
  return { success: status === "INACTIVE" ? "Conta desactivada." : "Conta marcada para eliminação." };
}
