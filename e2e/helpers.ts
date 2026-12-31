import { expect, type Browser, type Page } from "@playwright/test";
import { PASSWORD, people, type Person } from "./people";

export async function signIn(page: Page, person: Person, next?: string) {
  await page.goto("/login" + (next ? `?next=${encodeURIComponent(next)}` : ""));
  await page.getByLabel("Email").fill(people[person].email);
  await page.getByLabel("Password", { exact: true }).fill(PASSWORD);
  await page.getByRole("button", { name: "Entrar" }).click();
  await expect(page).not.toHaveURL(/\/login/);
}

/** A separate browser session for each person in a journey. */
export async function sessionFor(browser: Browser, person: Person, next?: string) {
  const page = await (await browser.newContext()).newPage();
  await signIn(page, person, next);
  return page;
}

/** Screens fail softly with an alert, so an alert is a failure unless the test expects it. */
export async function expectHealthy(page: Page) {
  await expect(page.locator("main").first()).toBeVisible();
  const alerts = await page.locator('main [role="alert"]').allTextContents();
  expect(alerts.filter((text) => text.trim()), page.url()).toEqual([]);
  await expect(page.locator("main").first(), page.url()).not.toContainText(/temporariamente indispon|não foi possível carregar|não puder?am ser carregad/i);
}
