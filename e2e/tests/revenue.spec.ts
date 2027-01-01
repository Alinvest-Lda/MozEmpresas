import { readFileSync } from "node:fs";
import { expect, test } from "@playwright/test";
import { expectHealthy, sessionFor, signIn, totp } from "../helpers";
import { PASSWORD, people } from "../people";

test("renovação: o segundo período soma-se, a factura tem NUIT e a exportação abre", async ({ page, browser }) => {
  await signIn(page, "subscriber");
  await page.goto("/dashboard/financeiro");
  await page.getByLabel("Nome legal").fill("Assinante de Ensaio, Limitada");
  await page.getByLabel("NUIT").fill("400 123 456");
  await page.getByRole("button", { name: "Guardar dados" }).click();
  await expect(page.getByText(/^Dados de facturação guardados/)).toBeVisible();

  const buy = async () => {
    await page.getByRole("button", { name: /^Contratar agora/ }).click();
    await expect(page.getByText("Serviço contratado.")).toBeVisible();
  };
  await page.goto("/dashboard/servicos/acompanhamento-ensaio");
  // The configured 3% is in the money price and not in the credits.
  await expect(page.getByText("206 MZN").first()).toBeVisible();
  await expect(page.locator(".service-checkout-price")).toContainText("200 créditos");
  await buy();
  await page.goto("/dashboard/servicos");
  const renewals = page.locator("#renovacoes");
  const first = await renewals.getByText(/^Activo até/).innerText();
  await renewals.getByRole("link", { name: "Renovar" }).click();
  await expect(page.getByText(/Esta empresa já tem o serviço até/)).toBeVisible();
  await buy();
  await page.goto("/dashboard/servicos");
  await expect(renewals.getByText(/^Activo até/)).toHaveCount(1);
  expect(await renewals.getByText(/^Activo até/).innerText()).not.toBe(first);

  await page.goto("/dashboard/financeiro");
  const download = page.waitForEvent("download");
  await page.getByRole("link", { name: "Exportar CSV" }).click();
  const csv = readFileSync((await (await download).path())!, "utf8");
  expect(csv.split("\r\n").filter((line) => line.includes("Acompanhamento de ensaio"))).toHaveLength(2);
  expect(csv).toContain("400123456");

  await page.getByRole("link", { name: /^INV-/ }).first().click();
  const sheet = page.locator(".document-sheet");
  await expect(sheet).toContainText("Assinante de Ensaio, Limitada");
  await expect(sheet).toContainText("NUIT: 400123456");
  await expect(sheet).toContainText("Período:");
  await expectHealthy(page);
  const stranger = await sessionFor(browser, "visitorBuyer");
  expect((await stranger.goto(page.url()))?.status()).toBe(404);
  expect((await stranger.goto("/dashboard/admin/monetizacao/exportar"))?.status()).toBe(403);

  const staff = await sessionFor(browser, "commercial");
  await staff.goto("/dashboard/admin/monetizacao/recorrentes");
  await expect(staff.getByText("Assinante Ensaio, Lda.")).toBeVisible();
  await expectHealthy(staff);

  const admin = await sessionFor(browser, "superAdmin");
  await admin.goto("/dashboard/admin/monetizacao/documentos");
  const rate = admin.getByLabel("Taxa acrescida aos preços (%)");
  await rate.fill("3,00");
  await admin.getByRole("button", { name: "Guardar dados" }).click();
  await expect(admin.getByText(/^Dados guardados/)).toBeVisible();
  await expect(rate).toHaveValue("3");
});

test("dois passos: a equipa activa, a password sozinha não chega e o Super Admin retira", async ({ page, browser, request }) => {
  await signIn(page, "recruit");
  await expect(page).toHaveURL(/\/dashboard\/conta\/dois-passos/);
  await page.goto("/dashboard/admin/parceiros/gestao");
  await expect(page).toHaveURL(/\/dashboard\/conta\/dois-passos/);
  await page.getByRole("button", { name: /^Activar verificação/ }).click();
  const secret = await page.locator(".second-factor-setup code").innerText();
  await page.getByLabel("Código de 6 algarismos").fill(totp(secret));
  await page.getByRole("button", { name: "Confirmar e activar" }).click();
  await expect(page.getByText("Verificação em dois passos activada.")).toBeVisible();
  await page.getByRole("link", { name: "Abrir área interna" }).click();
  await expect(page).toHaveURL(/\/dashboard\/admin$/);

  // A new session with the password only reaches neither the screens nor the data.
  const thief = await (await browser.newContext()).newPage();
  await thief.goto("/login");
  await thief.getByLabel("Email").fill(people.recruit.email);
  await thief.getByLabel("Password", { exact: true }).fill(PASSWORD);
  await thief.getByRole("button", { name: "Entrar" }).click();
  await expect(thief).toHaveURL(/\/verificacao/);
  await thief.goto("/dashboard/admin");
  await expect(thief).toHaveURL(/\/verificacao/);
  await thief.getByLabel("Código de 6 algarismos").fill(totp(secret) === "000000" ? "000001" : "000000");
  await thief.getByRole("button", { name: "Continuar" }).click();
  await expect(thief.getByText(/^Código incorrecto/)).toBeVisible();

  const api = process.env.NEXT_PUBLIC_SUPABASE_URL!, apikey = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!;
  const session = await (await request.post(`${api}/auth/v1/token?grant_type=password`, { headers: { apikey }, data: { email: people.superAdmin.email, password: PASSWORD } })).json();
  const headers = { apikey, authorization: `Bearer ${session.access_token}` };
  expect(await (await request.get(`${api}/rest/v1/platform_members`, { headers })).json()).toEqual([]);
  expect((await request.post(`${api}/rest/v1/rpc/admin_list_platform_users`, { headers, data: {} })).ok()).toBe(false);
  expect(await (await request.get(`${api}/rest/v1/business_categories?select=slug&limit=1`, { headers })).json()).toHaveLength(1);

  const admin = await sessionFor(browser, "superAdmin");
  await admin.goto("/dashboard/admin/usuarios?q=" + encodeURIComponent(people.recruit.name));
  await admin.getByText("Gerir conta").first().click();
  await admin.getByLabel("Justificação para retirar os dois passos").fill("Trocou de telemóvel");
  await admin.getByRole("button", { name: "Retirar dois passos" }).click();
  await expect(admin.getByText(/^Verificação em dois passos retirada/)).toBeVisible();
  await thief.close();
  const again = await sessionFor(browser, "recruit");
  await expect(again).toHaveURL(/\/dashboard\/conta\/dois-passos/);
});

test("avisos: preferência de email guardada e envio fechado a estranhos", async ({ page, request }) => {
  await signIn(page, "visitorBuyer");
  await page.goto("/dashboard/conta");
  await page.getByRole("button", { name: "Deixar de receber por email" }).click();
  await expect(page.getByText("Preferência de avisos guardada.")).toBeVisible();
  await expect(page.getByRole("button", { name: "Receber avisos por email" })).toBeVisible();
  expect((await request.post("/api/notificacoes/emails")).status()).toBe(401);
});
