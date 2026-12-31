import type { ReactNode } from "react";
import { requireSuperAdmin } from "@/lib/auth/super-admin";

export default async function DesignSystemLayout({ children }: { children: ReactNode }) {
  await requireSuperAdmin("/dashboard/admin/design-system");
  return children;
}
