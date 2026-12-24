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

  it("keeps System Admin out of financial settlement and critical approvals", () => {
    expect(hasPlatformRolePermission("system_admin", "partners.manage")).toBe(true);
    expect(hasPlatformRolePermission("system_admin", "commercial.manage")).toBe(false);
    expect(hasPlatformRolePermission("system_admin", "partners.contracts.approve")).toBe(false);
    expect(hasPlatformRolePermission("system_admin", "partners.exclusivity.approve")).toBe(false);
  });

  it("keeps operations and content roles within their functional boundaries", () => {
    expect(hasPlatformRolePermission("operations_manager", "businesses.manage")).toBe(true);
    expect(hasPlatformRolePermission("operations_manager", "opportunities.manage")).toBe(true);
    expect(hasPlatformRolePermission("operations_manager", "partners.view")).toBe(false);
    expect(hasPlatformRolePermission("operations_manager", "commercial.manage")).toBe(false);
    expect(hasPlatformRolePermission("content_manager", "content.manage")).toBe(true);
    expect(hasPlatformRolePermission("content_manager", "listings.manage")).toBe(true);
    expect(hasPlatformRolePermission("content_manager", "partners.manage")).toBe(false);
  });

  it("allows Commercial Managers financial access without partner administration", () => {
    expect(hasPlatformRolePermission("commercial_manager", "commercial.manage")).toBe(true);
    expect(hasPlatformRolePermission("commercial_manager", "partners.view")).toBe(true);
    expect(hasPlatformRolePermission("commercial_manager", "partners.manage")).toBe(false);
    expect(hasPlatformRolePermission("commercial_manager", "partners.contracts.approve")).toBe(false);
  });

  it("keeps intelligence and audit roles read-only", () => {
    for (const role of ["intelligence_analyst", "auditor"]) {
      expect(hasPlatformRolePermission(role, "partners.view")).toBe(true);
      expect(hasPlatformRolePermission(role, "partners.manage")).toBe(false);
      expect(hasPlatformRolePermission(role, "commercial.manage")).toBe(false);
    }
    expect(hasPlatformRolePermission("intelligence_analyst", "partners.intelligence.view")).toBe(true);
    expect(hasPlatformRolePermission("auditor", "platform.audit.view")).toBe(true);
  });

  it("does not grant implicit privileges to legacy role aliases", () => {
    for (const role of ["admin", "operator", "support"]) {
      expect(hasPlatformRolePermission(role, "platform.dashboard.view")).toBe(false);
      expect(hasPlatformRolePermission(role, "partners.manage")).toBe(false);
      expect(hasPlatformRolePermission(role, "commercial.manage")).toBe(false);
    }
  });

  it("keeps critical approvals available to Super Admin", () => {
    expect(hasPlatformRolePermission("super_admin", "partners.contracts.approve")).toBe(true);
    expect(hasPlatformRolePermission("super_admin", "partners.exclusivity.approve")).toBe(true);
  });

  it.each(["manager", "member", "viewer", "billing", "admin", "operator", "support", null, undefined, "", 1])(
    "rejects legacy or invalid partner portal role %s",
    (role) => {
      expect(hasPlatformRolePermission(role, "partners.manage")).toBe(false);
    },
  );
});
