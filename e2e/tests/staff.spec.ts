import { expect, test } from "@playwright/test";
import { PLATFORM_ROLE_PERMISSIONS } from "../../lib/auth/platform-permissions";
import { expectHealthy, signIn } from "../helpers";
import { people, type Person } from "../people";

const staff = (Object.keys(people) as Person[]).filter((key) => "role" in people[key] && !("withoutSecondFactor" in people[key]));
// Every screen of the internal menu with the permission that opens it; null is Super Admin only.
const screens: [string, string | null][] = [
  ["empresas", "businesses.view"], ["ofertas", "listings.view"], ["oportunidades", "opportunities.view"], ["avaliacoes", "content.manage"],
  ["confianca", "trust.review"], ["suporte", "support.manage"], ["contactos", "support.manage"], ["publicidade", null], ["monetizacao/creditos", null],
  ["repositorio", "content.manage"], ["categorias", "businesses.manage"], ["catalogo", "commercial.manage"], ["monetizacao", null],
  ["monetizacao/recorrentes", "commercial.manage"], ["monetizacao/documentos", "commercial.manage"],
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

test("créditos: o relatório financeiro aceita outro período", async ({ page }) => {
  await signIn(page, "superAdmin");
  await page.goto("/dashboard/admin/monetizacao/creditos");
  await page.getByLabel("De", { exact: true }).fill("2026-01-05");
  await page.getByRole("button", { name: "Actualizar relatório" }).click();
  await page.waitForURL(/from=2026-01-05/);
  await expect(page.getByLabel("De", { exact: true })).toHaveValue("2026-01-05");
  await expectHealthy(page);
});

const personal: [Person, string[]][] = [
  ["seller", ["", "/marketplace", "/empresas", "/oportunidades", "/publicidade", "/financeiro", "/monetizacao", "/monetizacao/creditos", "/servicos", "/rede", "/rede/empresa", "/guardados", "/suporte", "/conta", "/conta/dois-passos", "/acessos", "/confianca", "/notificacoes"]],
  ["superAdmin", ["/admin", ...screens.map(([path]) => "/admin/" + path)]],
];
for (const [person, paths] of personal) {
  test(`${people[person].name}: os ecrãs cabem num telemóvel`, async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await signIn(page, person);
    for (const path of paths) {
      await page.goto("/dashboard" + path);
      await expectHealthy(page);
      expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth), path).toBeLessThanOrEqual(1);
      await expect(page.locator("main h1"), path).toHaveCount(1);
    }
  });
}
