"use server";

import { redirect } from "next/navigation";
import { z } from "zod";
import { createClient } from "@/lib/supabase/server";
import { requireCompletedSecondFactor } from "@/lib/auth/second-factor";
import { getSiteUrl } from "@/lib/security/site-url";
import { isStrongPassword, PASSWORD_POLICY_MESSAGE } from "@/lib/security/password";
import { checkPasswordExposure, PASSWORD_CHECK_UNAVAILABLE_MESSAGE, PASSWORD_COMPROMISED_MESSAGE } from "@/lib/security/password-breach";

export type RecoveryState = { error?: string; success?: string };

const emailSchema = z.object({ email: z.string().trim().email() });
const passwordSchema = z.object({
  password: z.string().refine(isStrongPassword, PASSWORD_POLICY_MESSAGE),
  confirmPassword: z.string().refine(isStrongPassword, PASSWORD_POLICY_MESSAGE),
});

export async function requestPasswordReset(
  _state: RecoveryState,
  formData: FormData
): Promise<RecoveryState> {
  const parsed = emailSchema.safeParse({ email: formData.get("email") });
  if (!parsed.success) return { error: "Indique um endereço de email válido." };

  let supabase;
  try {
    supabase = await createClient();
  } catch {
    return { error: "O serviço de autenticação está temporariamente indisponível." };
  }

  const baseUrl = getSiteUrl();

  const { error } = await supabase.auth.resetPasswordForEmail(parsed.data.email, {
    redirectTo: new URL("/auth/confirm?next=/redefinir-password", baseUrl).toString(),
  });

  if (error) {
    return { error: "Não foi possível solicitar a recuperação. Tente novamente mais tarde." };
  }

  // Do not reveal whether an email is registered.
  return {
    success:
      "Se existir uma conta associada a esse email, receberá uma mensagem com os próximos passos. Verifique também a pasta de spam.",
  };
}

export async function setRecoveredPassword(
  _state: RecoveryState,
  formData: FormData
): Promise<RecoveryState> {
  const parsed = passwordSchema.safeParse({
    password: formData.get("password"),
    confirmPassword: formData.get("confirmPassword"),
  });

  if (!parsed.success || parsed.data.password !== parsed.data.confirmPassword) {
    return { error: `As passwords devem cumprir os requisitos de segurança e ser iguais. ${PASSWORD_POLICY_MESSAGE}` };
  }

  const exposure = await checkPasswordExposure(parsed.data.password);
  if (exposure.status === "compromised") return { error: PASSWORD_COMPROMISED_MESSAGE };
  if (exposure.status === "unavailable") return { error: PASSWORD_CHECK_UNAVAILABLE_MESSAGE };

  const supabase = await createClient();
  const { data: { user }, error: userError } = await supabase.auth.getUser();
  if (userError || !user) {
    return {
      error: "A sessão de recuperação não está válida ou expirou. Solicite um novo link.",
    };
  }

  await requireCompletedSecondFactor(supabase, user, "/redefinir-password");

  const { error } = await supabase.auth.updateUser({ password: parsed.data.password });
  if (error) return { error: "Não foi possível actualizar a password. Solicite um novo link se este tiver expirado." };

  await supabase.auth.signOut();
  redirect("/login?passwordReset=1");
}
