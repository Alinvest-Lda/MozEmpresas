import { expect, test } from "@playwright/test";
import { expectHealthy, sessionFor, signIn } from "../helpers";

test("verificação: pagamento com créditos, documentos privados, decisão e selo público", async ({ page, browser }) => {
  await signIn(page, "applicant");
  await page.goto("/dashboard/confianca");
  await page.getByRole("button", { name: /^Pedir verificação/i }).click();
  await expect(page).toHaveURL(/\/dashboard\/confianca\/[0-9a-f-]{36}/);
  const request = page.url().match(/[0-9a-f-]{36}/)![0];
  await page.getByRole("button", { name: "Pagar" }).click();
  await expect(page.getByRole("heading", { name: "Documentos" })).toBeVisible();

  await page.getByLabel(/^Ficheiro/).setInputFiles({ name: "alvara.pdf", mimeType: "application/pdf", buffer: Buffer.from("%PDF-1.4\n1 0 obj<</Type/Catalog>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n") });
  await page.getByLabel("Documento da lista").selectOption({ label: "Alvará" });
  await page.getByRole("button", { name: "Juntar documento" }).click();
  await expect(page.getByText("alvara.pdf").first()).toBeVisible();
  await page.getByRole("button", { name: "Enviar para análise" }).click();
  await expect(page.locator('[aria-labelledby="trust-state"]')).toContainText("Em análise");

  // Another customer cannot open the request.
  const stranger = await sessionFor(browser, "visitorBuyer");
  await stranger.goto("/dashboard/confianca/" + request);
  await expect(stranger.getByText("alvara.pdf")).toHaveCount(0);

  const staff = await sessionFor(browser, "commercial");
  await staff.goto("/dashboard/admin/confianca/" + request);
  await expectHealthy(staff);
  await staff.getByLabel("Decisão").selectOption("APPROVE");
  await staff.getByLabel(/^Justificação/).fill("Documentos conferidos e válidos.");
  await staff.getByRole("button", { name: "Registar decisão" }).click();
  await expect(staff.getByRole("button", { name: "Registar decisão" })).toHaveCount(0);

  await page.reload();
  await expect(page.locator('[aria-labelledby="trust-state"]')).toContainText("Documentos conferidos e válidos.");
  const visitor = await (await browser.newContext()).newPage();
  await visitor.goto("/empresas/candidata-ensaio");
  await expect(visitor.getByText("Empresa verificada").first()).toBeVisible();
});

test("Super Admin guarda a configuração M-Pesa sem expor as chaves", async ({ page }) => {
  await signIn(page, "superAdmin");
  await page.goto("/dashboard/admin/configuracoes/mpesa");
  await page.getByLabel("Ambiente").selectOption("sandbox");
  await page.getByLabel(/Shortcode/).fill("171717");
  await page.getByLabel("API Key").fill("chaveensaio".padEnd(32, "0"));
  await page.getByLabel(/Public Key/).fill("QUJD".repeat(80));
  await page.getByLabel(/^Justificação/).fill("Configuração inicial do ensaio");
  const saved = page.waitForResponse((response) => response.url().includes("/api/admin/integrations/mpesa") && response.request().method() !== "GET");
  await page.getByRole("button", { name: /Guardar/ }).click();
  const response = await saved;
  expect(response.status(), await response.text()).toBe(200);
  await page.reload();
  await expect(page.getByLabel(/Shortcode/)).toHaveValue("171717");
  await expect(page.getByLabel("API Key")).toHaveValue("");
  await expect(page.getByLabel("API Key")).toHaveAttribute("placeholder", /Já configurada/);
  expect(await page.content()).not.toContain("chaveensaio");
});
