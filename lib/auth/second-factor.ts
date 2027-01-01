import type { SupabaseClient, User } from "@supabase/supabase-js";
import { redirect } from "next/navigation";

export const SECOND_FACTOR_CHALLENGE_PATH = "/verificacao";
export const SECOND_FACTOR_SETUP_PATH = "/dashboard/conta/dois-passos";

export function verifiedFactor(user: Pick<User, "factors"> | null | undefined) {
  return user?.factors?.find((factor) => factor.factor_type === "totp" && factor.status === "verified") ?? null;
}

/** NONE: never activated. PENDING: this session still has to enter the code. DONE: code accepted. */
export type SecondFactorState = "NONE" | "PENDING" | "DONE";

export async function secondFactorState(supabase: SupabaseClient, user: Pick<User, "factors">): Promise<SecondFactorState> {
  if (!verifiedFactor(user)) return "NONE";
  const { data, error } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
  return !error && data?.currentLevel === "aal2" ? "DONE" : "PENDING";
}

export function challengePath(next: string) {
  return `${SECOND_FACTOR_CHALLENGE_PATH}?next=${encodeURIComponent(next)}`;
}

/** Every account that activated the second step completes it before opening a private area. */
export async function requireCompletedSecondFactor(supabase: SupabaseClient, user: Pick<User, "factors">, next: string) {
  if (await secondFactorState(supabase, user) === "PENDING") redirect(challengePath(next));
}

/** Internal staff must have the second step active, not only complete it when it exists. */
export async function requireStaffSecondFactor(supabase: SupabaseClient, user: Pick<User, "factors">, next: string) {
  const state = await secondFactorState(supabase, user);
  if (state === "PENDING") redirect(challengePath(next));
  if (state === "NONE") redirect(`${SECOND_FACTOR_SETUP_PATH}?equipa=1`);
}
