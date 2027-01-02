import { expect, test } from "@playwright/test";
import { expectHealthy, sessionFor, signIn } from "../helpers";
import { people } from "../people";

test("as páginas públicas abrem sem erros, também no telemóvel", async ({ page }) => {
  const errors: string[] = [];
  page.on("pageerror", (error) => errors.push(`${page.url()} ${error.message}`));
  for (const width of [1280, 390]) {
    await page.setViewportSize({ width, height: 844 });
    for (const path of ["/", "/empresas", "/empresas/vendas-ensaio", "/marketplace", "/oportunidades", "/profissionais", "/parceiros", "/publicidade", "/contactos", "/pesquisa?q=ensaio", "/repositorio", "/termos", "/privacidade", "/registo", "/recuperar-password"]) {
      const response = await page.goto(path);
      expect(response?.status(), path).toBe(200);
      await expectHealthy(page);
      const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
      expect(overflow, `${path} a ${width}px`).toBeLessThanOrEqual(1);
    }
  }
  // The React bundled with Next 15 can report error 418 when page data arrives while an element is
  // being hydrated; it recovers by itself and Next 16 fixes it. A mismatch caused by our own markup
  // happens on every visit, so each affected page must open cleanly when visited again.
  const hydration = errors.filter((error) => error.includes("Minified React error #418"));
  expect(errors.filter((error) => !hydration.includes(error))).toEqual([]);
  for (const url of new Set(hydration.map((error) => error.split(" ")[0]))) {
    await expect(async () => {
      errors.length = 0;
      await page.goto(url, { waitUntil: "load" });
      await page.waitForTimeout(500);
      expect(errors).toEqual([]);
    }).toPass({ timeout: 10_000 });
  }
});

test("o visitante chega a todas as áreas e à entrada em qualquer largura", async ({ page }) => {
  for (const width of [1280, 1000, 900, 390]) {
    await page.setViewportSize({ width, height: 800 });
    await page.goto("/termos");
    const menu = page.getByRole("button", { name: "Menu", exact: true });
    if (await menu.isVisible()) await menu.click();
    for (const name of ["Empresas", "Produtos e serviços", "Oportunidades", "Profissionais", "Parceiros", "Contactos", "Entrar", "Criar conta"]) {
      await expect(page.locator("header").getByRole("link", { name, exact: true }).filter({ visible: true }), `${name} a ${width}px`).toHaveCount(1);
    }
    expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth), `${width}px`).toBeLessThanOrEqual(1);
  }
});

test("áreas privadas exigem sessão e não abrem a contas sem permissão", async ({ page }) => {
  for (const path of ["/dashboard", "/dashboard/financeiro", "/dashboard/admin"]) {
    await page.goto(path);
    await expect(page, path).toHaveURL(/\/login/);
  }
  await signIn(page, "visitorBuyer");
  await page.goto("/dashboard/admin/usuarios");
  await expect(page).not.toHaveURL(/\/admin/);
  const response = await page.request.get("/api/admin/integrations/mpesa");
  expect(response.status()).toBe(403);
});

test("uma mensagem de contacto chega à equipa e fica tratada", async ({ page, browser }) => {
  const message = "Quero saber como registar a empresa no directório.";
  await page.goto("/contactos");
  await page.getByLabel("Nome completo").fill("Visitante Ensaio");
  await page.getByLabel("Email", { exact: false }).first().fill("visitante@e2e.test");
  await page.getByLabel("Assunto").selectOption("Registo de empresa");
  await page.getByLabel("Mensagem").fill(message);
  await page.getByRole("button", { name: /Enviar mensagem/ }).click();
  await expect(page.getByText("Mensagem enviada com sucesso")).toBeVisible();

  const staff = await sessionFor(browser, "operations", "/dashboard/admin/contactos");
  await staff.goto("/dashboard/admin/contactos");
  const item = staff.locator("article", { hasText: message });
  await item.getByLabel("Estado").selectOption("ANSWERED");
  await item.getByLabel(/Nota interna/).fill("Respondido por telefone");
  await item.getByRole("button", { name: "Guardar" }).click();
  await staff.waitForLoadState("networkidle");
  await staff.goto("/dashboard/admin/contactos?estado=ANSWERED");
  await expect(staff.locator("article", { hasText: message })).toContainText(people.operations.name);
});
