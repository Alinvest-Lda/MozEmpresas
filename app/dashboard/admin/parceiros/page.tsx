import { redirect } from "next/navigation";
import { requireSuperAdmin } from "@/lib/auth/super-admin";

export default async function PartnerAdminRedirect() {
  await requireSuperAdmin();
  redirect("/dashboard/admin/parceiros/gestao");
}
