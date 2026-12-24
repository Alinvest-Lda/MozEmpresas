"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { getSuperAdminContext } from "@/lib/auth/super-admin";

export async function setPlatformStaffActive(formData: FormData) {
  const userId = String(formData.get("userId") || "");
  const activeValue = String(formData.get("active") || "");
  const reason = String(formData.get("reason") || "").trim();
  const parsed = z.object({
    userId: z.string().uuid(),
    active: z.enum(["true", "false"]),
    reason: z.string().min(8).max(500),
  }).safeParse({ userId, active: activeValue, reason });
  if (!parsed.success) redirect("/dashboard/admin/usuarios?result=staff-invalid");

  const { supabase, user, authorized } = await getSuperAdminContext();
  if (!authorized || !user) redirect("/login?next=/dashboard/admin/usuarios");
  if (user.id === parsed.data.userId && parsed.data.active === "false") {
    redirect("/dashboard/admin/usuarios?result=staff-self");
  }

  const { error } = await supabase.rpc("admin_set_platform_staff_active", {
    p_user_id: parsed.data.userId,
    p_active: parsed.data.active === "true",
    p_reason: parsed.data.reason,
  });
  if (error) {
    const code = [
      "LAST_ACTIVE_SUPER_ADMIN_PROTECTED",
      "PLATFORM_STAFF_NOT_FOUND",
      "PLATFORM_STAFF_STATUS_UNCHANGED",
      "SELF_STAFF_REVOCATION_FORBIDDEN",
      "FORBIDDEN",
    ].find((value) => error.message.includes(value)) ?? "staff-update-failed";
    redirect("/dashboard/admin/usuarios?result=" + code);
  }

  revalidatePath("/dashboard/admin/usuarios");
  revalidatePath("/dashboard/admin/parceiros/gestao");
  revalidatePath("/dashboard/admin/suporte");
  revalidatePath("/dashboard/admin");
  redirect("/dashboard/admin/usuarios?result=staff-updated");
}


const PLATFORM_STAFF_ROLES = [
  "system_admin",
  "operations_manager",
  "content_manager",
  "commercial_manager",
  "partnerships_manager",
  "intelligence_analyst",
  "auditor",
  "super_admin",
] as const;

export async function setPlatformStaffRole(formData: FormData) {
  const userId = String(formData.get("userId") || "");
  const role = String(formData.get("role") || "");
  const reason = String(formData.get("reason") || "").trim();
  const parsed = z.object({
    userId: z.string().uuid(),
    role: z.enum(PLATFORM_STAFF_ROLES),
    reason: z.string().min(8).max(500),
  }).safeParse({ userId, role, reason });
  if (!parsed.success) redirect("/dashboard/admin/usuarios?result=role-invalid");

  const { supabase, user, authorized } = await getSuperAdminContext();
  if (!authorized || !user) redirect("/login?next=/dashboard/admin/usuarios");
  if (user.id === parsed.data.userId) {
    redirect("/dashboard/admin/usuarios?result=role-self");
  }

  const { error } = await supabase.rpc("admin_set_platform_staff_role", {
    p_user_id: parsed.data.userId,
    p_role: parsed.data.role,
    p_reason: parsed.data.reason,
  });
  if (error) {
    const code = [
      "LAST_ACTIVE_SUPER_ADMIN_PROTECTED",
      "PLATFORM_STAFF_NOT_FOUND",
      "PLATFORM_STAFF_ROLE_UNCHANGED",
      "FORBIDDEN",
      "INVALID_PLATFORM_ROLE",
    ].find((value) => error.message.includes(value)) ?? "role-update-failed";
    redirect("/dashboard/admin/usuarios?result=" + code);
  }

  revalidatePath("/dashboard/admin/usuarios");
  revalidatePath("/dashboard/admin/parceiros/gestao");
  revalidatePath("/dashboard/admin");
  redirect("/dashboard/admin/usuarios?result=role-updated");
}


export async function addPlatformStaffMember(formData: FormData) {
  const userId = String(formData.get("userId") || "");
  const role = String(formData.get("role") || "");
  const reason = String(formData.get("reason") || "").trim();
  const parsed = z.object({
    userId: z.string().uuid(),
    role: z.enum(PLATFORM_STAFF_ROLES),
    reason: z.string().min(8).max(500),
  }).safeParse({ userId, role, reason });
  if (!parsed.success) redirect("/dashboard/admin/usuarios?result=staff-add-invalid");

  const { supabase, user, authorized } = await getSuperAdminContext();
  if (!authorized || !user) redirect("/login?next=/dashboard/admin/usuarios");
  if (user.id === parsed.data.userId) redirect("/dashboard/admin/usuarios?result=staff-self");

  const { error } = await supabase.rpc("admin_add_platform_staff", {
    p_user_id: parsed.data.userId,
    p_role: parsed.data.role,
    p_reason: parsed.data.reason,
  });
  if (error) {
    const code = [
      "PLATFORM_STAFF_ALREADY_EXISTS",
      "PLATFORM_USER_NOT_ACTIVE",
      "PLATFORM_USER_NOT_FOUND",
      "FORBIDDEN",
      "INVALID_PLATFORM_ROLE",
    ].find((value) => error.message.includes(value)) ?? "staff-add-failed";
    redirect("/dashboard/admin/usuarios?result=" + code);
  }
  revalidatePath("/dashboard/admin/usuarios");
  revalidatePath("/dashboard/admin");
  redirect("/dashboard/admin/usuarios?result=staff-added");
}
