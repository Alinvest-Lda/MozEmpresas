import { describe, expect, it } from "vitest";
import { hasPlatformRolePermission } from "../lib/auth/platform-permissions";

describe("internal partner-management role permissions", () => {
  it("allows Partnerships Managers to maintain institutional partner records", () => {
    expect(hasPlatformRolePermission("partnerships_manager", "partners.view")).toBe(true);
    expect(hasPlatformRolePermission("partnerships_manager", "partners.manage")).toBe(true);
    expect(hasPlatformRolePermission("partnerships_manager", "partners.contracts.manage")).toBe(true);
    expect(hasPlatformRolePermission("partnerships_manager", "partners.campaigns.manage")).toBe(true);
  });

  it("does not grant contract or exclusivity approval to Partnerships Managers", () => {
    expect(hasPlatformRolePermission("partnerships_manager", "partners.contracts.approve")).toBe(false);
    expect(hasPlatformRolePermission("partnerships_manager", "partners.exclusivity.approve")).toBe(false);
  });

  it("does not grant commercial settlement or platform-user administration", () => {
    expect(hasPlatformRolePermission("partnerships_manager", "commercial.manage")).toBe(false);
    expect(hasPlatformRolePermission("partnerships_manager", "platform.users.manage")).toBe(false);
  });

  it("keeps critical approvals available to Super Admin", () => {
    expect(hasPlatformRolePermission("super_admin", "partners.contracts.approve")).toBe(true);
    expect(hasPlatformRolePermission("super_admin", "partners.exclusivity.approve")).toBe(true);
  });

  it.each(["manager", "member", "viewer", "billing", "admin", null, undefined, "", 1])(
    "rejects legacy or invalid partner portal role %s",
    (role) => {
      expect(hasPlatformRolePermission(role, "partners.manage")).toBe(false);
    },
  );
});
