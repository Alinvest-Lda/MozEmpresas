import { expect, test, type Page } from "@playwright/test";
import { expectHealthy, sessionFor, signIn } from "../helpers";

const campaign = (page: Page, title: string) => page.locator("article").filter({ has: page.getByRole("heading", { name: title, exact: true }) });
const maputo = (minutes: number) => new Date(Date.now() + minutes * 60_000).toLocaleString("sv-SE", { timeZone: "Africa/Maputo" }).replace(" ", "T").slice(0, 16);

test("publicidade: formato, compra com créditos, exibição pública, pagamento confirmado e estorno", async ({ page: business, browser }) => {
  test.setTimeout(90_000);
  const commercial = await sessionFor(browser, "commercial");
  await commercial.goto("/dashboard/admin/catalogo?tipo=BUSINESS_AD");
  await commercial.getByText("Adicionar formato de publicidade").click();
  const format = commercial.locator("form").filter({ has: commercial.getByRole("button", { name: "Adicionar" }) });
  await format.getByLabel("Nome").fill("Faixa do Directório");
  await format.getByLabel(/^Código/).fill("FAIXA_DIR_7");
  await format.getByLabel(/^Espaço/).selectOption({ label: "Directório · Billboard / faixa" });
  await format.getByLabel("Preço (MZN)").fill("1500");
  await format.getByLabel("Preço em créditos").fill("100");
  await format.getByLabel("Duração (dias)").fill("7");
  await format.getByLabel("Campanhas em simultâneo").fill("3");
  await format.getByLabel("Justificação").fill("Formato do ensaio");
  await format.getByRole("button", { name: "Adicionar" }).click();
  await expect(commercial.getByRole("heading", { name: "Faixa do Directório" })).toBeVisible();

  await signIn(business, "applicant");
  const order = async (title: string, minutes: number, button: string, success: string) => {
    await business.goto("/dashboard/publicidade");
    await business.getByLabel("Início da campanha").fill(maputo(minutes));
    await business.getByLabel(/^Nome da campanha/).fill(title);
    await business.getByRole("button", { name: button }).click();
    await expect(business).toHaveURL(new RegExp("success=" + success));
    await expectHealthy(business);
    await expect(business.getByText(title, { exact: true })).toBeVisible();
  };
  // The current minute has already begun, so this one starts at once.
  await order("Campanha imediata", 0, "Activar com créditos", "credits");
  await expect(business.getByText("Activa", { exact: true })).toBeVisible();

  const visitor = await (await browser.newContext()).newPage();
  await visitor.goto("/empresas");
  await expect(visitor.getByText("Campanha imediata").first()).toBeVisible();
  await expect.poll(async () => { await business.reload(); return business.getByText(/^[1-9]\d* impressões/).count(); }).toBe(1);

  await order("Campanha futura", 3 * 24 * 60, "Activar com créditos", "credits");
  await order("Campanha paga", 2 * 24 * 60, "Solicitar pagamento M-Pesa", "mpesa");

  const staff = await sessionFor(browser, "superAdmin");
  await staff.goto("/dashboard/admin/publicidade");
  await campaign(staff, "Campanha paga").getByLabel(/^Referência M-Pesa/).fill("ENSAIO123");
  await campaign(staff, "Campanha paga").getByRole("button", { name: /^Confirmar liquidação/ }).click();
  await expect(campaign(staff, "Campanha paga")).toContainText("Referência ENSAIO123");
  await campaign(staff, "Campanha futura").getByLabel("Motivo do cancelamento").fill("Pedido do anunciante");
  await campaign(staff, "Campanha futura").getByRole("button", { name: /^Cancelar campanha/ }).click();
  await expect(campaign(staff, "Campanha futura")).toContainText("Cancelada");

  await business.reload();
  await expect(business.getByText("Pagamento confirmado · aguarda activação")).toBeVisible();
  await expect(business.getByText("Cancelada", { exact: true })).toBeVisible();

  // The paid campaign left a document, and a past one can be bought again without filling in everything.
  await business.goto("/dashboard/financeiro");
  await expect(business.getByText("Publicidade: Campanha paga")).toBeVisible();
  await business.goto("/dashboard/publicidade");
  await business.getByRole("link", { name: "Repetir a campanha Campanha imediata" }).click();
  await expect(business.getByText(/^A repetir "Campanha imediata"/)).toBeVisible();
  await expect(business.locator('input[name="title"]')).toHaveValue("Campanha imediata");
});
