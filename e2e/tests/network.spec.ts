import { expect, test } from "@playwright/test";
import { expectHealthy, sessionFor, signIn } from "../helpers";
import { people } from "../people";

test("um profissional escolhe ser público, é encontrado e recebe uma ligação", async ({ page, browser }) => {
  await signIn(page, "seller");
  await page.goto("/dashboard/rede");
  await page.getByLabel("Função ou título profissional").fill("Consultor de ensaio");
  await page.getByLabel(/^Competências/).fill("Ensaiologia, Logística");
  await page.getByLabel("Associar à empresa").selectOption({ label: "Vendas Ensaio, Lda." });
  await page.getByLabel("Visibilidade").selectOption("PUBLIC");
  await page.getByRole("button", { name: "Guardar perfil profissional" }).click();
  await expect(page.getByText("Perfil profissional actualizado.")).toBeVisible();

  // Visible to signed-in people only: a visitor does not find it.
  const visitor = await (await browser.newContext()).newPage();
  await visitor.goto("/profissionais?q=Ensaiologia");
  await expect(visitor.getByText("Nenhum perfil público corresponde à pesquisa.")).toBeVisible();

  await page.getByLabel("Visibilidade").selectOption("WEB");
  await page.getByRole("button", { name: "Guardar perfil profissional" }).click();
  await expect(page.getByRole("link", { name: "Ver o meu perfil público →" })).toBeVisible();

  await visitor.goto("/pesquisa?q=Ensaiologia");
  await visitor.getByRole("link", { name: new RegExp(people.seller.name) }).click();
  await expect(visitor.getByRole("heading", { level: 1, name: people.seller.name })).toBeVisible();
  expect(await visitor.content()).not.toContain(people.seller.email);
  await expectHealthy(visitor);
  const profile = visitor.url();
  await visitor.getByRole("link", { name: "Ver a empresa" }).click();
  await expect(visitor.getByRole("heading", { name: "Profissionais da empresa" })).toBeVisible();
  await visitor.goto(profile);
  await visitor.getByRole("link", { name: "Entrar para pedir ligação" }).click();
  await expect(visitor).toHaveURL(/\/login\?next=/);

  // An opportunity that asks for the skill leads to the person, and back.
  await page.goto("/dashboard/oportunidades");
  await page.getByLabel("Título").first().fill("Apoio a ensaios");
  await page.getByLabel("Tipo").first().selectOption({ index: 1 });
  await page.getByLabel("Localização").first().fill("Nampula");
  await page.getByLabel("Descrição").first().fill("Procuramos apoio para um projecto.");
  await page.getByLabel(/^Competências procuradas/).first().fill("ensaiologia");
  await page.getByRole("button", { name: "Publicar oportunidade" }).click();
  await expect(page).toHaveURL(/publish=success/);
  await visitor.goto("/pesquisa?q=Ensaiologia&local=Nampula");
  await visitor.getByRole("link", { name: /Apoio a ensaios/ }).click();
  await visitor.getByRole("link", { name: "Ensaiologia", exact: true }).click();
  await visitor.getByRole("link", { name: new RegExp(people.seller.name) }).click();
  await visitor.getByRole("link", { name: /Apoio a ensaios/ }).click();
  await expect(visitor.getByRole("heading", { level: 1, name: "Apoio a ensaios" })).toBeVisible();
  await visitor.goto("/pesquisa?q=Ensaiologia&local=Lichinga");
  await expect(visitor.getByText("Não encontrámos correspondências.")).toBeVisible();

  // The company's offer shows the person, and the opportunity shows both.
  await page.goto("/dashboard/marketplace?tab=vender");
  const offer = page.locator("form").filter({ has: page.getByRole("button", { name: "Publicar oferta →" }) });
  await offer.getByLabel("Título").or(offer.locator('[name="title"]')).first().fill("Gestão de ensaios");
  await offer.locator('[name="description"]').fill("Serviço de gestão para empresas.");
  await offer.locator('[name="type"]').selectOption("SERVICE");
  await offer.locator('[name="business_id"]').selectOption({ label: "Vendas Ensaio, Lda." });
  await offer.getByLabel(/^Competências envolvidas/).fill("ensaiologia");
  await offer.getByRole("button", { name: "Publicar oferta →" }).click();
  await expect(page).toHaveURL(/publish=success/);
  await visitor.goto("/marketplace?q=Ensaiologia");
  await visitor.getByRole("link", { name: /Gestão de ensaios/ }).click();
  await expect(visitor.getByRole("heading", { name: "Com quem pode tratar" })).toBeVisible();
  await expect(visitor.getByRole("link", { name: new RegExp("^" + people.seller.name) })).toBeVisible();
  await expectHealthy(visitor);
  await visitor.getByRole("link", { name: /Apoio a ensaios/ }).click();
  await expect(visitor.getByRole("heading", { name: "Quem tem estas competências." })).toBeVisible();
  await expect(visitor.getByRole("link", { name: new RegExp("^" + people.seller.name) })).toBeVisible();
  await expect(visitor.getByRole("link", { name: /Gestão de ensaios/ })).toBeVisible();
  await expectHealthy(visitor);
  await page.goto(visitor.url());
  await expect(page.getByText("O seu perfil tem 1 de 1: Ensaiologia.")).toBeVisible();

  const buyer = await sessionFor(browser, "visitorBuyer", "/dashboard");
  await buyer.goto("/dashboard/rede");
  await buyer.getByLabel(/^Competências/).fill("Ensaiologia");
  await buyer.getByRole("button", { name: "Guardar perfil profissional" }).click();
  await expect(buyer.getByText("Competências em comum: Ensaiologia")).toBeVisible();
  await expect(buyer.getByRole("heading", { name: "Para as suas competências" })).toBeVisible();
  await buyer.goto(profile);
  await buyer.getByRole("button", { name: /guardar/i }).click();
  await expect(buyer.getByRole("status")).toBeVisible();
  await buyer.getByRole("link", { name: "Pedir ligação" }).click();
  await buyer.getByRole("button", { name: "Enviar pedido" }).click();
  await expect(buyer.getByText("Pedido de ligação enviado.")).toBeVisible();
  await buyer.goto("/dashboard/guardados");
  await expect(buyer.getByRole("link", { name: new RegExp("PESSOA.*" + people.seller.name) })).toBeVisible();

  await page.goto("/dashboard/rede?tab=incoming");
  await page.getByRole("button", { name: "Aceitar" }).click();
  await expect(page.getByText("Relação actualizada.")).toBeVisible();
  await buyer.goto("/dashboard/rede");
  await buyer.getByPlaceholder(/^Nota privada/).fill("Nota só minha");
  await buyer.getByRole("button", { name: "Guardar nota" }).click();
  await expect(buyer.getByText("Nota de contacto guardada.")).toBeVisible();
  await page.goto("/dashboard/rede");
  await expect(page.getByText("Nota só minha")).toHaveCount(0);

  await page.getByText("Terminar ligação").click();
  await page.getByRole("button", { name: "Confirmar o fim da ligação" }).click();
  await expect(page.getByText("A sua rede ainda está vazia", { exact: false })).toBeVisible();

  await page.goto("/dashboard/rede?tab=history");
  await expect(page.getByText(/aceite em .* ligação terminada em/)).toBeVisible();
  await expect(page.getByText("Competências em comum: Ensaiologia")).toHaveCount(0);

  // Closing the profile takes effect at once, also for who has the address.
  await page.getByLabel("Visibilidade").selectOption("PRIVATE");
  await page.getByRole("button", { name: "Guardar perfil profissional" }).click();
  await expect(page.getByText("Perfil profissional actualizado.")).toBeVisible();
  expect((await visitor.goto(profile))?.status()).toBe(404);
});

test("as relações da empresa ficam na rede e só a equipa as vê", async ({ page, browser }) => {
  await signIn(page, "seller");
  await page.goto("/dashboard/contactos");
  await expect(page).toHaveURL(/\/dashboard\/rede\/empresa$/);
  await page.getByLabel("Nome completo *").first().fill("Fornecedora de Ensaio");
  await page.getByRole("button", { name: "Guardar", exact: true }).click();
  await expect(page.getByText("Alteração guardada.")).toBeVisible();
  await page.getByLabel("Estado de Fornecedora de Ensaio").selectOption({ label: "Activa" });
  await page.getByRole("button", { name: "Actualizar estado" }).click();
  await expect(page.getByText("Estado alterado de Em aberto para Activa.")).toBeVisible();
  await expectHealthy(page);

  const outsider = await sessionFor(browser, "applicant", "/dashboard/rede/empresa");
  await outsider.goto("/dashboard/rede/empresa");
  await expect(outsider.getByRole("heading", { level: 1, name: "Relações da empresa" })).toBeVisible();
  await expect(outsider.getByText("Fornecedora de Ensaio")).toHaveCount(0);
});
