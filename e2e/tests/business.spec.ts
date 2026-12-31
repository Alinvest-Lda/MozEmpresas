import { expect, test } from "@playwright/test";
import { expectHealthy, sessionFor, signIn } from "../helpers";

test("uma pessoa cria a empresa e ela aparece no directório", async ({ page, browser }) => {
  await signIn(page, "founder");
  await page.goto("/dashboard/empresas?view=criar");
  await page.getByLabel("Nome da empresa").fill("Obras do Índico, Lda.");
  await page.getByLabel("Actividade principal").selectOption({ label: "Construção de ensaio" });
  await page.getByLabel("Localização").fill("Beira");
  await page.getByLabel("Apresentação da empresa").fill("Construção e manutenção de edifícios.");
  await page.getByRole("button", { name: "Criar perfil da empresa" }).click();
  await expect(page).toHaveURL(/\/dashboard\/empresas$/);
  await expect(page.locator("main")).toContainText("Obras do Índico, Lda.");
  await expectHealthy(page);

  const visitor = await (await browser.newContext()).newPage();
  await visitor.goto("/empresas?q=" + encodeURIComponent("Obras do Índico"));
  await visitor.getByRole("link", { name: /Obras do Índico/ }).first().click();
  await expect(visitor.getByRole("heading", { level: 1 })).toContainText("Obras do Índico");
});

test("venda completa: oferta, pedido, negociação, conclusão e avaliação", async ({ page, browser }) => {
  await signIn(page, "seller");
  await page.goto("/dashboard/marketplace?tab=vender");
  const form = page.locator("form", { has: page.getByRole("button", { name: /Publicar oferta/ }) });
  await form.getByLabel("Empresa").selectOption({ label: "Vendas Ensaio, Lda." });
  await form.getByLabel("Título").fill("Capacetes de protecção");
  await form.getByLabel("Descrição").fill("Capacetes certificados para obra.");
  await form.getByLabel("Preço em MZN").fill("850");
  await form.getByRole("button", { name: /Publicar oferta/ }).click();
  await expect(page).toHaveURL(/publish=/);
  await expect(page).not.toHaveURL(/publish=(error|forbidden)/);

  const buyer = await sessionFor(browser, "visitorBuyer");
  await buyer.goto("/marketplace?q=Capacetes");
  await buyer.locator('a[href^="/marketplace/"]', { hasText: "Capacetes de protecção" }).click();
  await buyer.getByLabel("Quantidade").fill("20");
  await buyer.getByLabel("Mensagem").fill("Precisamos de 20 unidades em Maputo.");
  await buyer.getByRole("button", { name: /Enviar pedido de contacto/ }).click();
  await expect(buyer).toHaveURL(/request=[0-9a-f-]{36}/);
  const order = new URL(buyer.url()).searchParams.get("request")!;

  for (const [status, label] of [["CONTACTED", "Contactado"], ["NEGOTIATING", "Em negociação"], ["AGREED", "Acordado"], ["COMPLETED", "Concluído"]]) {
    await page.goto("/dashboard/marketplace?tab=negociacoes");
    const row = page.locator(".commerce-list-row", { has: page.locator(`a[href$="${order}"]`) });
    await row.locator('select[name="status"]').selectOption(status);
    await row.getByRole("button", { name: "Actualizar" }).click();
    await expect(page).toHaveURL(/status=/);
    await expect(page).not.toHaveURL(/status=error/);
    await buyer.goto("/dashboard/marketplace/pedidos/" + order);
    await expect(buyer.locator(".page-summary strong")).toHaveText(new RegExp(label, "i"));
  }
  await buyer.getByLabel("Classificação").selectOption("5");
  await buyer.getByLabel(/Comentário/).fill("Entrega rápida e material conforme.");
  await buyer.getByRole("button", { name: "Publicar avaliação" }).click();
  await expect(buyer).toHaveURL(/avaliacao=/);
  await buyer.goto("/empresas/vendas-ensaio");
  await expect(buyer.getByText("Entrega rápida e material conforme.")).toBeVisible();
});

test("oportunidade: publicação, candidatura e decisão comunicada", async ({ page, browser }) => {
  await signIn(page, "publisher");
  await page.goto("/dashboard/oportunidades");
  const form = page.locator("form", { has: page.getByRole("button", { name: "Publicar oportunidade" }) });
  await form.getByLabel("Título").fill("Programa de apoio a pequenas empresas");
  await form.locator('select[name="type"]').selectOption({ index: 1 });
  await form.getByLabel("Descrição").fill("Apoio técnico durante seis meses a empresas em crescimento.");
  await form.getByRole("button", { name: "Publicar oportunidade" }).click();
  await expect(page.getByText("Programa de apoio a pequenas empresas").first()).toBeVisible();

  const applicant = await sessionFor(browser, "applicant");
  await applicant.goto("/oportunidades?q=" + encodeURIComponent("Programa de apoio"));
  await applicant.locator('a[href^="/oportunidades/programa-de-apoio"]').first().click();
  await applicant.getByLabel("Responder em nome de").selectOption({ label: "Candidata Ensaio, Lda." });
  await applicant.getByLabel("Mensagem de participação").fill("Temos equipa disponível.");
  await applicant.locator('form:has(textarea[name="cover_note"]) button[type="submit"]').click();
  await expect(applicant.getByText("A sua participação está registada.")).toBeVisible();

  await page.goto("/dashboard/oportunidades");
  await page.getByRole("link", { name: /Candidaturas recebidas/ }).click();
  await page.getByLabel("Decisão").selectOption({ index: 1 });
  await page.getByLabel("Nota para o candidato").fill("Vamos marcar uma reunião.");
  await page.getByRole("button", { name: "Comunicar decisão" }).click();
  await page.waitForLoadState("networkidle");
  await applicant.goto("/dashboard/candidaturas");
  await expect(applicant.getByText("Vamos marcar uma reunião.")).toBeVisible();

  // The person who published edits, closes and reopens it from the same list.
  await page.goto("/dashboard/oportunidades");
  const record = page.locator("article.record", { hasText: "Programa de apoio" });
  await record.getByText("Editar oportunidade").click();
  await record.getByLabel("Localização").fill("Nampula");
  await record.getByRole("button", { name: "Guardar alterações" }).click();
  await page.waitForURL(/edit=updated/);
  await expect(record.locator(".record-head")).toContainText("Nampula");
  await record.getByRole("button", { name: "Encerrar" }).click();
  await expect(record.locator(".status-pill")).toHaveText("Encerrada");
  await record.getByRole("button", { name: "Reabrir" }).click();
  await expect(record.locator(".status-pill")).toHaveText("Publicada");
});

test("suporte: o pedido é aberto pelo cliente e respondido pela equipa", async ({ page, browser }) => {
  await signIn(page, "seller");
  await page.goto("/dashboard/suporte");
  await page.getByLabel("Assunto").fill("Dúvida sobre créditos");
  await page.getByLabel("Mensagem").first().fill("Como consulto o saldo de créditos da empresa?");
  await page.getByRole("button", { name: /Abrir atendimento/ }).click();
  await expect(page.locator(".support-ticket", { hasText: "Dúvida sobre créditos" })).toBeVisible();

  const staff = await sessionFor(browser, "operations");
  await staff.goto("/dashboard/admin/suporte");
  const ticket = staff.locator("article", { hasText: "Dúvida sobre créditos" });
  await ticket.getByLabel("Resposta do backoffice").fill("O saldo está em Créditos, no menu lateral.");
  await ticket.locator('form:has(textarea[name="body"]) button[type="submit"]').click();
  await staff.waitForLoadState("networkidle");
  await page.goto("/dashboard/suporte");
  await expect(page.getByText("O saldo está em Créditos, no menu lateral.")).toBeVisible();
});

test("sem M-Pesa disponível para clientes, o método não é apresentado nas compras", async ({ page }) => {
  await signIn(page, "seller");
  await page.goto("/dashboard/monetizacao/creditos");
  await expect(page.locator('select[name="payment_method"] option')).toHaveText(["Transferência bancária"]);
  await page.goto("/dashboard/servicos/verificacao-ensaio");
  await expectHealthy(page);
  await expect(page.locator('option[value="MPESA"]')).toHaveCount(0);
});
