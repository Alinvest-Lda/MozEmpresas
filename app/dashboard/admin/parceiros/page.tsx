import { redirect } from "next/navigation";
import { requirePlatformPermission } from "@/lib/auth/platform-permissions";

export default async function PartnerAdminRedirect() {
  await requirePlatformPermission("partners.manage","/dashboard/admin/parceiros");
  redirect("/dashboard/admin/parceiros/gestao");
}
