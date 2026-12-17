import "server-only";

import { createServiceRoleClient } from "@/lib/supabase/service-role";

/**
 * Restricted reads for server-rendered Super Admin pages only.
 * Call after getSuperAdminContext() has verified the current session.
 * Never import this helper into Client Components or Server Actions.
 */
export function createSuperAdminReadClient(authorized: boolean) {
  if (!authorized) {
    throw new Error("FORBIDDEN: Super Admin authorisation is required.");
  }
  return createServiceRoleClient();
}
