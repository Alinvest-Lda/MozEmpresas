"use server";

import { redirect } from "next/navigation";
import { requireSuperAdmin } from "@/lib/auth/super-admin";

export type PartnerAccessState = { error?: string };

/**
 * External Partner SaaS onboarding was retired.
 * Institutional partners are managed by the internal MozEmpresas backoffice.
 */
export async function createPartnerAccess(_formData: FormData): Promise<void> {
  await requireSuperAdmin();
  redirect("/dashboard/admin/parceiros/gestao?error=portal-retired");
}

export async function activatePartnerAccess(
  _state: PartnerAccessState,
  _formData: FormData,
): Promise<PartnerAccessState> {
  return {
    error: "A activação de contas externas de parceiros foi descontinuada. A gestão é feita internamente pelo MozEmpresas.",
  };
}
