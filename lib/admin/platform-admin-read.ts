import "server-only";

import { createServiceRoleClient } from "@/lib/supabase/service-role";
import { requirePlatformPermission, type PlatformPermission } from "@/lib/auth/platform-permissions";

/**
 * Restricted service-role reads for internal platform administration.
 * The current authenticated user's DB-backed permission is checked before
 * the elevated client is created. Never use in client components.
 */
export async function createPlatformAdminReadClient(permission: PlatformPermission) {
  await requirePlatformPermission(permission, "/dashboard/admin/parceiros/gestao");
  return createServiceRoleClient();
}
