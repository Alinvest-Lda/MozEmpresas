"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { createServiceRoleClient } from "@/lib/supabase/service-role";
import { getSuperAdminContext } from "@/lib/auth/super-admin";
import { landingPath } from "@/lib/auth/landing";
import { SECOND_FACTOR_SETUP_PATH, secondFactorState, verifiedFactor } from "@/lib/auth/second-factor";
import { safeInternalRedirect } from "@/lib/security/redirect";

export type ChallengeState = { error?: string };
export type EnrolmentState = { error?: string; factorId?: string; qrCode?: string; secret?: string };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const code = (formData: FormData) => String(formData.get("code") ?? "").replace(/\s/g, "");
const WRONG_CODE = "Código incorrecto ou expirado. Use o código que a aplicação mostra agora.";

/** Completes sign-in for an account that has the second step active. */
export async function verifySecondFactor(_state: ChallengeState, formData: FormData): Promise<ChallengeState> {
  const value = code(formData);
  if (!/^\d{6}$/.test(value)) return { error: "Indique os 6 algarismos do código." };
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  const factor = verifiedFactor(user);
  if (!factor) redirect("/dashboard");
  const { error } = await supabase.auth.mfa.challengeAndVerify({ factorId: factor.id, code: value });
  if (error) return { error: error.status === 429 ? "Demasiadas tentativas. Aguarde um momento e tente de novo." : WRONG_CODE };
  redirect(await landingPath(supabase, user.id, safeInternalRedirect(formData.get("next"))) ?? "/dashboard");
}

/** Issues a new key. It only protects the account after the first code is confirmed. */
export async function startSecondFactor(): Promise<EnrolmentState> {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  if (verifiedFactor(user)) redirect(SECOND_FACTOR_SETUP_PATH);
  for (const factor of user.factors ?? []) {
    if (factor.status === "unverified") await supabase.auth.mfa.unenroll({ factorId: factor.id });
  }
  const { data, error } = await supabase.auth.mfa.enroll({ factorType: "totp", friendlyName: "Aplicação de códigos", issuer: "MozEmpresas" });
  if (error || !data) return { error: "Não foi possível iniciar a activação. Tente novamente." };
  return { factorId: data.id, qrCode: data.totp.qr_code, secret: data.totp.secret };
}

export async function confirmSecondFactor(state: EnrolmentState, formData: FormData): Promise<EnrolmentState> {
  const factorId = String(formData.get("factorId") ?? "");
  const value = code(formData);
  if (!UUID.test(factorId) || !/^\d{6}$/.test(value)) return { ...state, error: "Indique os 6 algarismos do código." };
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  const { error } = await supabase.auth.mfa.challengeAndVerify({ factorId, code: value });
  if (error) return { ...state, error: WRONG_CODE };
  revalidatePath("/dashboard", "layout");
  redirect(`${SECOND_FACTOR_SETUP_PATH}?activada=1`);
}

/** Customers can turn it off with a valid code. Internal staff cannot. */
export async function disableSecondFactor(_state: ChallengeState, formData: FormData): Promise<ChallengeState> {
  const value = code(formData);
  if (!/^\d{6}$/.test(value)) return { error: "Indique os 6 algarismos do código." };
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  const factor = verifiedFactor(user);
  if (!factor || await secondFactorState(supabase, user) !== "DONE") redirect(SECOND_FACTOR_SETUP_PATH);
  const { data: member, error: memberError } = await supabase.from("platform_members").select("active").eq("user_id", user.id).maybeSingle();
  if (memberError || member?.active) return { error: "As contas da equipa mantêm sempre a verificação em dois passos." };
  const { error: codeError } = await supabase.auth.mfa.challengeAndVerify({ factorId: factor.id, code: value });
  if (codeError) return { error: WRONG_CODE };
  const { error } = await supabase.auth.mfa.unenroll({ factorId: factor.id });
  if (error) return { error: "Não foi possível desactivar. Tente novamente." };
  await supabase.auth.refreshSession();
  redirect(`${SECOND_FACTOR_SETUP_PATH}?desactivada=1`);
}

/** For someone who lost the phone. Recorded before the key is removed. */
export async function resetManagedSecondFactor(formData: FormData) {
  const page = "/dashboard/admin/usuarios?result=";
  const userId = String(formData.get("userId") ?? "");
  const reason = String(formData.get("reason") ?? "").trim();
  if (!UUID.test(userId) || reason.length < 8 || reason.length > 500) redirect(page + "invalid");
  const { supabase, authorized } = await getSuperAdminContext();
  if (!authorized) redirect("/login?next=/dashboard/admin/usuarios");
  const { error } = await supabase.rpc("admin_authorize_second_factor_reset", { p_user_id: userId, p_reason: reason });
  if (error) redirect(page + (error.message.includes("SECOND_FACTOR_NOT_FOUND") ? "factor-none" : "factor-failed"));
  const admin = createServiceRoleClient();
  const { data, error: listError } = await admin.auth.admin.mfa.listFactors({ userId });
  const removals = await Promise.all((data?.factors ?? []).map((factor) => admin.auth.admin.mfa.deleteFactor({ userId, id: factor.id })));
  revalidatePath("/dashboard/admin/usuarios");
  redirect(page + (listError || removals.some((item) => item.error) ? "factor-failed" : "factor-reset"));
}
