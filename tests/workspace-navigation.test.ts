import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { dashboardNavGroups, isWorkspaceNavActive, workspaceNavGroups } from "../lib/navigation/dashboard";

const files = (dir: string): string[] => readdirSync(dir).flatMap((name) => {
  const path = join(dir, name);
  return statSync(path).isDirectory() ? files(path) : path.endsWith(".tsx") ? [path] : [];
});
const marked = (groups: ReturnType<typeof workspaceNavGroups>, pathname: string) =>
  groups.flatMap((group) => group.links).filter(([href]) => isWorkspaceNavActive(groups, pathname, href)).map(([href]) => href);

describe("navigation of the private areas", () => {
  it("marks one link, the most specific one, for each page", () => {
    const business = workspaceNavGroups({});
    for (const [href] of business.flatMap((group) => group.links)) expect(marked(business, href)).toEqual([href]);
    expect(marked(business, "/dashboard/marketplace/123")).toEqual(["/dashboard/marketplace"]);
    expect(marked(business, "/dashboard/monetizacao/creditos")).toEqual(["/dashboard/monetizacao/creditos"]);
    const staff = workspaceNavGroups({ platformAccess: "partnership_manager", canViewPlatformDashboard: true, canViewPartners: true, canManagePartners: true });
    expect(marked(staff, "/dashboard/admin/parceiros/controlo")).toEqual(["/dashboard/admin/parceiros/controlo"]);
  });

  it("offers the internal areas only with their own permission", () => {
    expect(workspaceNavGroups({ canViewPartners: true })).toBe(dashboardNavGroups);
    const links = workspaceNavGroups({ platformAccess: "auditor", canViewPartners: true }).at(-1)?.links.map(([href]) => href);
    expect(links).toEqual(["/dashboard/admin/parceiros"]);
  });

  it("gives every link its own icon", () => {
    const icons = readFileSync("components/nav-icon.tsx", "utf8");
    const admin = [...readFileSync("components/admin/admin-shell.tsx", "utf8").matchAll(/href:"([^"]+)"/g)].map((match) => match[1]);
    const business = [{}, { platformAccess: "super_admin" }].flatMap((access) => workspaceNavGroups(access)).flatMap((group) => group.links.map(([href]) => href));
    expect(admin.length).toBeGreaterThan(15);
    for (const href of [...admin, ...business]) expect(icons, href).toContain(`"${href}": "`);
  });

  it("chooses files only through the shared field", () => {
    expect(["app", "components"].flatMap(files).filter((path) => readFileSync(path, "utf8").includes('type="file"'))).toEqual([join("components", "file-input.tsx")]);
  });
});
