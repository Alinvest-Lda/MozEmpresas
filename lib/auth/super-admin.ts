import { createClient } from "@/lib/supabase/server";
import { redirect } from "next/navigation";
import { secondFactorState } from "@/lib/auth/second-factor";

/**
 * Server-side gate for global platform administration.
 * Authorization fails closed if the user, membership, or role cannot be verified.
 */
export async function getSuperAdminContext() {
  const supabase = await createClient();
  const { data: { user }, error: userError } = await supabase.auth.getUser();

  if (userError || !user) {
    return { supabase, user: null, authorized: false };
  }

  const { data: member, error: memberError } = await supabase
    .from("platform_members")
    .select("role, active")
    .eq("user_id", user.id)
    .maybeSingle();

  return {
    supabase,
    user,
    authorized: !memberError && member?.active === true && member.role === "super_admin"
      && await secondFactorState(supabase, user) === "DONE",
  };
}

/** Server-only authorization guard, kept outside a "use server" action module. */
export async function requireSuperAdmin(nextPath = "/dashboard/admin/parceiros") {
  const { user, authorized } = await getSuperAdminContext();
  if (!user) redirect(`/login?next=${encodeURIComponent(nextPath)}`);
  if (!authorized) redirect("/dashboard/admin");
  return user;
}
