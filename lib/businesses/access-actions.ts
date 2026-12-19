"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import type { SupabaseClient } from "@supabase/supabase-js";
import { requireNormalAccount } from "@/lib/auth/access";

const schema = z.object({
  businessId: z.string().uuid(),
  userId: z.string().uuid(),
  role: z.enum(["admin", "operator", "member", "viewer"]),
});
const memberSchema = schema.pick({ businessId: true, userId: true });

async function manager(
  supabase: SupabaseClient,
  businessId: string,
  userId: string,
) {
  const { data: profile, error: profileError } = await supabase
    .from("profiles")
    .select("account_status")
    .eq("id", userId)
    .maybeSingle();
  // Keep legacy profiles with an unset status consistent with the normal-account guard.
  if (profileError || !profile || (profile.account_status && profile.account_status !== "ACTIVE")) return false;

  const { data: business } = await supabase
    .from("businesses")
    .select("id, owner_id")
    .eq("id", businessId)
    .is("archived_at", null)
    .maybeSingle();
  if (!business) return false;
  if (business.owner_id === userId) return true;

  const { data: member } = await supabase
    .from("business_members")
    .select("role")
    .eq("business_id", businessId)
    .eq("user_id", userId)
    .in("role", ["owner", "admin"])
    .maybeSingle();
  return Boolean(member);
}

export async function updateBusinessMemberRole(formData: FormData) {
  const parsed = schema.safeParse({
    businessId: formData.get("businessId"),
    userId: formData.get("userId"),
    role: formData.get("role"),
  });
  if (!parsed.success) redirect("/dashboard/acessos?status=invalid-request");

  const context = await requireNormalAccount();
  const supabase = context.supabase;
  const user = context.user;
  if (!user || !(await manager(supabase, parsed.data.businessId, user.id))) {
    redirect("/dashboard/acessos?status=permission-denied");
  }
  if (user.id === parsed.data.userId) redirect("/dashboard/acessos?status=self-change-protected");

  const { data: current, error: currentError } = await supabase
    .from("business_members")
    .select("role")
    .eq("business_id", parsed.data.businessId)
    .eq("user_id", parsed.data.userId)
    .maybeSingle();
  if (currentError || !current) redirect("/dashboard/acessos?status=member-not-found");
  if (current.role === "owner") redirect("/dashboard/acessos?status=owner-protected");
  if (current.role === parsed.data.role) redirect("/dashboard/acessos?status=role-unchanged");

  const { data: updated, error } = await supabase
    .from("business_members")
    .update({ role: parsed.data.role })
    .eq("business_id", parsed.data.businessId)
    .eq("user_id", parsed.data.userId)
    .neq("role", "owner")
    .select("id")
    .maybeSingle();
  if (error) redirect("/dashboard/acessos?status=role-error");
  if (!updated) redirect("/dashboard/acessos?status=member-not-found");

  revalidatePath("/dashboard/acessos");
  revalidatePath("/dashboard");
  redirect("/dashboard/acessos?status=role-updated");
}

export async function removeBusinessMember(formData: FormData) {
  const parsed = memberSchema.safeParse({
    businessId: formData.get("businessId"),
    userId: formData.get("userId"),
  });
  if (!parsed.success) redirect("/dashboard/acessos?status=invalid-request");

  const context = await requireNormalAccount();
  const supabase = context.supabase;
  const user = context.user;
  if (!user || !(await manager(supabase, parsed.data.businessId, user.id))) {
    redirect("/dashboard/acessos?status=permission-denied");
  }
  if (user.id === parsed.data.userId) redirect("/dashboard/acessos?status=self-change-protected");

  const { data: member, error: memberError } = await supabase
    .from("business_members")
    .select("role")
    .eq("business_id", parsed.data.businessId)
    .eq("user_id", parsed.data.userId)
    .maybeSingle();
  if (memberError || !member) redirect("/dashboard/acessos?status=member-not-found");
  if (member.role === "owner") redirect("/dashboard/acessos?status=owner-protected");

  const { data: removed, error } = await supabase
    .from("business_members")
    .delete()
    .eq("business_id", parsed.data.businessId)
    .eq("user_id", parsed.data.userId)
    .neq("role", "owner")
    .select("id")
    .maybeSingle();
  if (error) redirect("/dashboard/acessos?status=access-error");
  if (!removed) redirect("/dashboard/acessos?status=member-not-found");

  // The database trigger writes the immutable access-audit event in the same transaction.
  revalidatePath("/dashboard/acessos");
  revalidatePath("/dashboard");
  redirect("/dashboard/acessos?status=access-revoked");
}


export async function revokeBusinessInvitation(formData: FormData) {
  const parsed = z.object({
    invitationId: z.string().uuid(),
    reason: z.string().trim().min(8).max(500),
  }).safeParse({
    invitationId: formData.get("invitationId"),
    reason: formData.get("reason"),
  });
  if (!parsed.success) redirect("/dashboard/acessos?view=convites&status=invalid-request");

  const context = await requireNormalAccount();
  if (!context.user) redirect("/login");
  const { error } = await context.supabase.rpc("revoke_business_invitation", {
    p_invitation_id: parsed.data.invitationId,
    p_reason: parsed.data.reason,
  });
  if (error) redirect(error.message.includes("INVITATION_NOT_PENDING") ? "/dashboard/acessos?view=convites&status=invitation-stale" : "/dashboard/acessos?view=convites&status=invitation-revoke-error");

  revalidatePath("/dashboard/acessos");
  redirect("/dashboard/acessos?view=convites&status=invitation-revoked");
}
