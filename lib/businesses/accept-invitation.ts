"use server";

import { createHash } from "crypto";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { requireNormalAccount } from "@/lib/auth/access";

export async function acceptBusinessInvitation(formData: FormData) {
  const token = String(formData.get("token") || "");
  if (!/^[a-f0-9]{64}$/.test(token)) redirect("/dashboard/acessos?invite=invalid");

  const context = await requireNormalAccount();
  if (!context.user?.email) redirect("/login");

  const tokenHash = createHash("sha256").update(token).digest("hex");
  const { error } = await context.supabase.rpc("accept_business_invitation", {
    p_token_hash: tokenHash,
  });

  if (error) {
    if (
      error.message.includes("INVALID_OR_EXPIRED_BUSINESS_INVITATION") ||
      error.message.includes("BUSINESS_NOT_AVAILABLE")
    ) {
      redirect("/dashboard/acessos?invite=invalid");
    }
    if (error.message.includes("ALREADY_BUSINESS_MEMBER")) {
      redirect("/dashboard/acessos?invite=already-member");
    }
    redirect("/dashboard/acessos?invite=error");
  }

  revalidatePath("/dashboard");
  revalidatePath("/dashboard/acessos");
  redirect("/dashboard/acessos?invite=accepted");
}
