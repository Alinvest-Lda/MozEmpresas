import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { headers } from "next/headers";
import { requireCompletedSecondFactor } from "@/lib/auth/second-factor";
import { safeInternalRedirect } from "@/lib/security/redirect";

export type AccountType = "empresa" | "profissional" | "parceiro";

function normalizeAccountType(value: unknown): AccountType {
  if (value === "parceiro") return "parceiro";
  return value === "profissional" ? "profissional" : "empresa";
}

export async function getCurrentAccountContext() {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) {
    return {
      supabase,
      user: null,
      accountType: null as AccountType | null,
      accountStatus: null as string | null,
      contextError: false,
    };
  }

  const [{ data: profile, error: profileError }, { data: isPartner, error: partnerError }] = await Promise.all([
    supabase
      .from("profiles")
      .select("user_type,account_status")
      .eq("id", user.id)
      .maybeSingle(),
    supabase.rpc("is_partner_account"),
  ]);

  // Account classification is an authorization boundary. A failed partner lookup
  // must never silently downgrade a partner to a normal business account.
  const contextError = !!profileError || !profile || !!partnerError || typeof isPartner !== "boolean";

  return {
    supabase,
    user,
    accountType: contextError
      ? null
      : isPartner || profile.user_type === "parceiro"
        ? "parceiro" as const
        : normalizeAccountType(profile.user_type),
    accountStatus: contextError ? "UNKNOWN" : profile.account_status ?? "ACTIVE",
    contextError,
  };
}

export async function requireNormalAccount() {
  const context = await getCurrentAccountContext();
  if (!context.user) redirect("/login");
  await requireCompletedSecondFactor(context.supabase, context.user, safeInternalRedirect((await headers()).get("x-moz-pathname")) ?? "/dashboard");
  if (context.contextError) redirect("/login?error=account_context");
  if (context.accountType === "parceiro") redirect("/?partner_portal=retired");
  if (context.accountStatus !== "ACTIVE") redirect("/login?inactive=1");
  return context;
}

export async function requirePartnerAccount(): Promise<
  Awaited<ReturnType<typeof getCurrentAccountContext>> & {
    partnerContext: { account_id: string; member_role: string; account_status: string };
  }
> {
  // External Partner SaaS access has been retired. Keep this guard central so
  // pages and server actions fail closed even when called outside the UI.
  redirect("/?partner_portal=retired");
}
