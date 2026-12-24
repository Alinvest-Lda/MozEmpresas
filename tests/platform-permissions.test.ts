import { describe, expect, it } from "vitest";
import {
  hasPlatformRolePermission,
  PLATFORM_PERMISSION_KEYS,
} from "../lib/auth/platform-permissions";

describe("platform RBAC role boundaries", () => {
  it("grants the full permission catalogue only to super_admin", () => {
    for (const permission of PLATFORM_PERMISSION_KEYS) {
      expect(hasPlatformRolePermission("super_admin", permission)).toBe(true);
    }
  });

  it("allows partnership managers to operate partnerships without final approvals", () => {
    expect(hasPlatformRolePermission("partnerships_manager", "partners.manage")).toBe(true);
    expect(hasPlatformRolePermission("partnerships_manager", "partners.contracts.manage")).toBe(true);
    expect(hasPlatformRolePermission("partnerships_manager", "partners.exclusivity.manage")).toBe(true);
    expect(hasPlatformRolePermission("partnerships_manager", "partners.campaigns.manage")).toBe(true);
    expect(hasPlatformRolePermission("partnerships_manager", "partners.referrals.manage")).toBe(true);
    expect(hasPlatformRolePermission("partnerships_manager", "partners.intelligence.view")).toBe(true);
    expect(hasPlatformRolePermission("partnerships_manager", "partners.reports.manage")).toBe(true);
    expect(hasPlatformRolePermission("partnerships_manager", "partners.contracts.approve")).toBe(false);
    expect(hasPlatformRolePermission("partnerships_manager", "partners.exclusivity.approve")).toBe(false);
    expect(hasPlatformRolePermission("partnerships_manager", "platform.roles.manage")).toBe(false);
    expect(hasPlatformRolePermission("partnerships_manager", "platform.users.manage")).toBe(false);
  });

  it("keeps intelligence and audit roles read-only", () => {
    expect(hasPlatformRolePermission("intelligence_analyst", "analytics.view")).toBe(true);
    expect(hasPlatformRolePermission("intelligence_analyst", "partners.intelligence.view")).toBe(true);
    expect(hasPlatformRolePermission("intelligence_analyst", "partners.manage")).toBe(false);
    expect(hasPlatformRolePermission("auditor", "platform.audit.view")).toBe(true);
    expect(hasPlatformRolePermission("auditor", "partners.view")).toBe(true);
    expect(hasPlatformRolePermission("auditor", "partners.manage")).toBe(false);
  });

  it("fails closed for unknown roles and permission values", () => {
    expect(hasPlatformRolePermission("unknown_role", "partners.view")).toBe(false);
    expect(hasPlatformRolePermission(null, "partners.view")).toBe(false);
    expect(hasPlatformRolePermission(undefined, "partners.view")).toBe(false);
  });
});
