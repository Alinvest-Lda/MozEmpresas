import { expect, test } from "@playwright/test";
import { PLATFORM_ROLE_PERMISSIONS } from "../../lib/auth/platform-permissions";
import { expectHealthy, signIn } from "../helpers";
import { people, type Person } from "../people";

const staff = (Object.keys(people) as Person[]).filter((key) => "role" in people[key]);
// Every screen of the internal menu with the permission that opens it; null is Super Admin only.
const screens: [string, string | null][] = [
  ["empresas", "businesses.view"], ["ofertas", "listings.view"], ["oportunidades", "opportunities.view"], ["avaliacoes", "content.manage"],
  ["confianca", "trust.review"], ["suporte", "support.manage"], ["contactos", "support.manage"], ["publicidade", null], ["monetizacao/creditos", null],
  ["repositorio", "content.manage"], ["categorias", "businesses.manage"], ["catalogo", "commercial.manage"], ["monetizacao", null],
  ["parceiros/gestao", "partners.view"], ["parceiros/controlo", "partners.manage"], ["parceiros/reconciliacao", "commercial.manage"],
  ["usuarios", null], ["configuracoes/mpesa", null], ["notificacoes", null], ["notificacoes-falhadas", null], ["armazenamento", null],
];

for (const person of staff) {
  test(`${people[person].name}: abre só as áreas do seu cargo`, async ({ page }) => {
    const role = (people[person] as { role: string }).role;
    const permissions = PLATFORM_ROLE_PERMISSIONS[role] as readonly string[];
    await signIn(page, person);
    await page.goto("/dashboard/admin");
    await expectHealthy(page);
    for (const [path, permission] of screens) {
      const url = "/dashboard/admin/" + path;
      const allowed = role === "super_admin" || (permission !== null && permissions.includes(permission));
      await page.goto(url);
      await expect(page.locator(`#admin-navigation a[href="${url}"]`), `menu ${url}`).toHaveCount(allowed ? 1 : 0);
      if (!allowed) {
        expect(new URL(page.url()).pathname, `${url} não devia abrir`).toBe("/dashboard/admin");
        continue;
      }
      expect(new URL(page.url()).pathname).toBe(url);
      await expectHealthy(page);
    }
  });
}
