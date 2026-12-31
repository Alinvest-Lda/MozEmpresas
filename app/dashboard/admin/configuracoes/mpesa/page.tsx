import { redirect } from "next/navigation";
import { getSuperAdminContext } from "@/lib/auth/super-admin";
import MpesaConfigurationForm from "./mpesa-configuration-form";

export const dynamic = "force-dynamic";

export default async function MpesaConfigurationPage() {
  const { authorized } = await getSuperAdminContext();
  if (!authorized) redirect("/dashboard/admin");
  return <MpesaConfigurationForm />;
}
