import { expect, test, type Page } from "@playwright/test";
import { expectHealthy, sessionFor, signIn } from "../helpers";
import { people } from "../people";

const management = "/dashboard/admin/parceiros/gestao", control = "/dashboard/admin/parceiros/controlo";
const partner = "Fundação Nacional de Ensaio";

/** Value for a date or datetime-local field, in Maputo time. */
const inDays = (days: number, withTime = false) =>
  new Date(Date.now() + days * 86_400_000).toLocaleString("sv-SE", { timeZone: "Africa/Maputo" }).replace(" ", "T").slice(0, withTime ? 16 : 10);

/** Contracts, executions and reports keep their form on a second line, in the same table body. */
const record = (page: Page, section: string, text: string) =>
  page.locator("section").filter({ has: page.getByRole("heading", { name: section, exact: true }) }).locator("tbody").filter({ hasText: text });

/** Opens a collapsed form of the management screen. */
async function openForm(page: Page, title: string) {
  const form = page.locator("details").filter({ has: page.locator("summary", { hasText: title }) }).first();
  if (await form.getAttribute("open") === null) await form.locator("summary").click();
  return form;
}
async function saved(page: Page, code: string) {
  await expect(page).toHaveURL(new RegExp(`[?&]saved=${code}(&|$)`));
  await expectHealthy(page);
}
const row = (page: Page, section: string, text: string) =>
  page.locator("section").filter({ has: page.getByRole("heading", { name: section, exact: true }) }).locator("tbody tr").filter({ hasText: text });

test("parceiros: do contrato à factura paga e ao relatório entregue, por cargo", async ({ page: partnerships, browser }) => {
  test.setTimeout(150_000);
  const commercial = await sessionFor(browser, "commercial");
  await commercial.goto("/dashboard/admin/catalogo?tipo=PARTNER_AD");
  await commercial.getByText("Adicionar formato para parceiros").click();
  const format = commercial.locator("form").filter({ has: commercial.getByRole("button", { name: "Adicionar" }) });
  await format.getByLabel("Nome").fill("Faixa institucional");
  await format.getByLabel(/^Código/).fill("FAIXA_INST");
  await format.getByLabel(/^Espaço/).selectOption({ label: "Oportunidades · Billboard / faixa" });
  await format.getByLabel("Preço (MZN)").fill("30000");
  await format.getByLabel("Duração (dias)").fill("30");
  await format.getByLabel("Descrição").fill("Faixa na página de oportunidades.");
  await format.getByLabel("Justificação").fill("Formato do ensaio");
  await format.getByRole("button", { name: "Adicionar" }).click();
  await expect(commercial.getByRole("heading", { name: "Faixa institucional" })).toBeVisible();

  await signIn(partnerships, "partnerships");
  await partnerships.goto(management);
  let form = await openForm(partnerships, "Nova entidade parceira");
  await form.getByLabel("Nome da organização").fill(partner);
  await form.getByRole("button", { name: "Criar entidade" }).click();
  await saved(partnerships, "partner");

  form = await openForm(partnerships, "Novo contrato");
  await form.getByLabel("Código do contrato").fill("PAR-ENSAIO-1");
  await form.getByLabel("Valor contratado (MZN)").fill("30000");
  await form.getByLabel("Objecto / título").fill("Parceria de ensaio");
  await form.getByLabel("Início").fill(inDays(0));
  await form.getByLabel("Fim").fill(inDays(60));
  await form.getByRole("button", { name: "Registar contrato" }).click();
  await saved(partnerships, "contract");

  form = await openForm(partnerships, "Carregar documento");
  await form.getByLabel("Associação").selectOption({ label: "Contrato · PAR-ENSAIO-1 · Parceria de ensaio" });
  await form.getByLabel("Tipo de documento").selectOption({ label: "Contrato assinado" });
  await form.getByLabel("Designação").fill("Contrato assinado");
  await form.getByLabel(/^Ficheiro/).setInputFiles({ name: "contrato.pdf", mimeType: "application/pdf", buffer: Buffer.from("%PDF-1.4\n1 0 obj<</Type/Catalog>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n") });
  await form.getByRole("button", { name: "Carregar e registar versão" }).click();
  await saved(partnerships, "document");

  // Partnerships prepare the contract; only the Super Admin approves it.
  await expect(record(partnerships, "Contratos", "PAR-ENSAIO-1").getByText("Gerir contrato")).toBeHidden();
  const superAdmin = await sessionFor(browser, "superAdmin");
  await superAdmin.goto(management);
  let contract = record(superAdmin, "Contratos", "PAR-ENSAIO-1");
  await contract.getByText("Gerir contrato").click();
  await contract.getByLabel("Documento assinado").selectOption({ index: 1 });
  await contract.getByLabel("Justificação").fill("Contrato conferido e assinado");
  await contract.getByRole("button", { name: "Guardar transição" }).click();
  await saved(superAdmin, "contract-transition");
  contract = record(superAdmin, "Contratos", "PAR-ENSAIO-1");
  await expect(contract.getByRole("cell", { name: "Activo", exact: true })).toBeVisible();

  await partnerships.goto(management);
  form = await openForm(partnerships, "Pedido / execução interna");
  await form.getByLabel("Contrato (opcional)").selectOption({ label: "PAR-ENSAIO-1 · Parceria de ensaio" });
  await form.getByLabel("Título").fill("Campanha institucional");
  await form.getByLabel("Prazo").fill(inDays(10, true));
  await form.getByLabel("Responsável de operações").selectOption({ label: `${people.operations.name} · Gestor de operações` });
  await form.getByRole("button", { name: "Criar ordem de execução" }).click();
  await saved(partnerships, "engagement");
  const due = await record(partnerships, "Execução e pedidos", "Campanha institucional").getByLabel("Prazo").inputValue();
  for (const status of ["Definição de âmbito", "A aguardar aprovação", "Aprovado", "Em curso", "Em análise", "Entregue", "Encerrado"]) {
    const execution = record(partnerships, "Execução e pedidos", "Campanha institucional");
    // The deadline typed in Maputo time must survive every update.
    await expect(execution.getByLabel("Prazo")).toHaveValue(due);
    await execution.getByLabel("Estado").selectOption({ label: status });
    await execution.getByLabel("Justificação").fill("Avanço do ensaio: " + status);
    await execution.getByRole("button", { name: "Guardar alterações" }).click();
    await saved(partnerships, "engagement-status");
    await expect(record(partnerships, "Execução e pedidos", "Campanha institucional").getByLabel("Estado").locator("option:checked")).toHaveText(status);
  }
  const operations = await sessionFor(browser, "operations");
  await operations.goto("/dashboard/notificacoes");
  await expect(operations.getByText(/Campanha institucional/).first()).toBeVisible();

  form = await openForm(partnerships, "Criar campanha em nome do parceiro");
  await form.getByLabel("Contrato associado").selectOption({ label: "PAR-ENSAIO-1 · Parceria de ensaio" });
  await form.getByLabel("Título da campanha").fill("Faixa da fundação");
  await form.getByLabel("Preço acordado (MZN)").fill("30000");
  await form.getByLabel("Início previsto").fill(inDays(0, true));
  await form.getByLabel("Fim previsto").fill(inDays(20, true));
  await form.getByRole("button", { name: "Criar campanha no backoffice" }).click();
  await saved(partnerships, "campaign");

  await commercial.goto(management);
  form = await openForm(commercial, "Emitir factura");
  await form.getByLabel("Contrato").selectOption({ label: "PAR-ENSAIO-1 · Parceria de ensaio" });
  await form.getByLabel(/^Campanha/).selectOption({ label: "Faixa da fundação" });
  await form.getByLabel("N.º documento").fill("FT-ENSAIO-1");
  await form.getByLabel("Valor (MZN)").fill("30000");
  await form.getByRole("button", { name: "Emitir factura" }).click();
  await saved(commercial, "invoice");
  form = await openForm(commercial, "Registar transferência bancária");
  await form.getByLabel("Contrato").selectOption({ label: "PAR-ENSAIO-1 · Parceria de ensaio" });
  await form.getByLabel(/^Campanha/).selectOption({ label: "Faixa da fundação" });
  await form.getByLabel(/^Factura/).selectOption({ index: 1 });
  await form.getByLabel("Valor recebido (MZN)").fill("30000");
  await form.getByLabel("Referência bancária").fill("TRF-ENSAIO-1");
  await form.getByRole("button", { name: "Registar pagamento pendente" }).click();
  await saved(commercial, "transfer");
  const transfer = row(commercial, "Pagamentos e transferências", "TRF-ENSAIO-1");
  await transfer.getByLabel(/^Comprovativo/).setInputFiles({ name: "transferencia.pdf", mimeType: "application/pdf", buffer: Buffer.from("%PDF-1.4\n1 0 obj<</Type/Catalog>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n") });
  await transfer.getByRole("button", { name: "Confirmar" }).click();
  await saved(commercial, "verified");
  await expect(row(commercial, "Facturas e documentos", "FT-ENSAIO-1")).toContainText("Pago");
  // Paid, the campaign goes on air and the public sees it.
  const campaign = superAdmin.locator("article").filter({ hasText: "Faixa da fundação" });
  await expect(async () => {
    await superAdmin.goto("/dashboard/admin/publicidade?origem=parceiro");
    await expect(campaign.getByLabel("Actualizar estado")).toBeVisible({ timeout: 1_000 });
  }).toPass({ timeout: 20_000 });
  await campaign.getByLabel("Actualizar estado").selectOption({ label: "Activa" });
  await campaign.getByLabel(/^Justificação/).fill("Pagamento conferido, pronta a sair");
  await campaign.getByRole("button", { name: "Guardar estado" }).click();
  await expect(superAdmin).toHaveURL(/result=success/);
  const visitor = await (await browser.newContext()).newPage();
  await visitor.goto("/oportunidades");
  await expect(visitor.getByText("Faixa da fundação").first()).toBeVisible();

  await commercial.goto("/dashboard/admin/parceiros/reconciliacao");
  await expect(commercial.getByText("Não foram detectadas inconsistências")).toBeVisible();

  form = await openForm(partnerships, "Entrega de relatório");
  await form.getByLabel("Título").fill("Relatório final");
  await form.getByLabel("Canal").selectOption({ label: "Link partilhado" });
  await form.getByLabel(/^Link externo/).fill("https://example.org/relatorio.pdf");
  await form.getByLabel(/^Emails destinatários/).fill("ana.nunes@example.org, direccao@example.org\nfinancas@example.org");
  await form.getByRole("button", { name: "Registar relatório" }).click();
  await saved(partnerships, "report");
  await expect(record(partnerships, "Relatórios e entregas", "Relatório final")).toContainText("ana.nunes@example.org, direccao@example.org, financas@example.org");
  for (const status of ["Pronto", "Entregue"]) {
    const report = record(partnerships, "Relatórios e entregas", "Relatório final");
    await report.getByLabel("Estado").selectOption({ label: status });
    await report.getByLabel("Evidência").fill("Acta da reunião 12");
    await report.getByLabel("Justificação").fill("Relatório " + status.toLowerCase());
    await report.getByRole("button", { name: "Actualizar" }).click();
    await saved(partnerships, "report-transition");
  }

  await partnerships.goto(control);
  const renewal = partnerships.locator("article").filter({ hasText: "PAR-ENSAIO-1" });
  await renewal.getByLabel("Decisão").selectOption({ label: "Renovação em curso" });
  await renewal.getByLabel("Data de seguimento").fill(inDays(15));
  await renewal.getByLabel(/^Justificação/).fill("Reunião marcada com a direcção");
  await renewal.getByRole("button", { name: "Guardar plano" }).click();
  await saved(partnerships, "renewal");
  await partnerships.getByLabel("Título").fill("Preparar proposta");
  await partnerships.getByLabel("Contexto").fill("Proposta de renovação anual");
  await partnerships.locator("form").filter({ hasText: "Nova acção" }).getByLabel("Prazo").fill(inDays(5));
  await partnerships.getByRole("button", { name: "Criar acção" }).click();
  await saved(partnerships, "action");
  const action = partnerships.locator("article").filter({ hasText: "Preparar proposta" });
  await action.getByLabel("Estado").selectOption({ label: "Resolvido" });
  await action.getByLabel("Decisão").selectOption({ label: "Renovar" });
  await action.getByLabel("Nota/resultado").fill("Proposta enviada e aceite");
  await action.getByRole("button", { name: "Guardar" }).click();
  await saved(partnerships, "action");

  const auditor = await sessionFor(browser, "auditor");
  await auditor.goto(management);
  await expectHealthy(auditor);
  const timeline = auditor.locator("section").filter({ has: auditor.getByRole("heading", { name: "Linha temporal institucional e financeira" }) });
  for (const event of ["Estado do contrato actualizado", "Estado da execução actualizado", "Estado do relatório actualizado", "Renovação do contrato actualizada"]) {
    await expect(timeline.getByText(event).first()).toBeVisible();
  }
  await expect(auditor.getByRole("button", { name: /Criar|Registar|Emitir|Guardar|Confirmar/ })).toHaveCount(0);
});
