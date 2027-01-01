import { expect, type Browser, type Page } from "@playwright/test";
import { createHmac } from "node:crypto";
import { mkdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { PASSWORD, people, TOTP_SECRET, type Person } from "./people";

/** The code an authenticator app shows now. */
export function totp(secret = TOTP_SECRET) {
  const bits = [...secret.replace(/=+$/, "")].map((letter) => "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".indexOf(letter).toString(2).padStart(5, "0")).join("");
  const key = Buffer.from((bits.match(/.{8}/g) ?? []).map((byte) => Number.parseInt(byte, 2)));
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(Math.floor(Date.now() / 30_000)));
  const hash = createHmac("sha1", key).update(counter).digest();
  return String((hash.readUInt32BE(hash[19] & 15) & 0x7fffffff) % 1_000_000).padStart(6, "0");
}

/**
 * Completing the second step ends the account's other unfinished sign-ins, so
 * parallel tests that share a member of the staff sign in one at a time.
 */
async function oneAtATime(person: Person, work: () => Promise<void>) {
  const lock = join(tmpdir(), `mozempresas-e2e-${person}.lock`);
  const deadline = Date.now() + 30_000;
  for (;;) {
    try { mkdirSync(lock); break; } catch {
      if (Date.now() > deadline) throw new Error(`Another test kept the sign-in of ${person}.`);
      await new Promise((resolve) => setTimeout(resolve, 100));
    }
  }
  try { await work(); } finally { rmSync(lock, { recursive: true, force: true }); }
}

export async function signIn(page: Page, person: Person, next?: string) {
  const account = people[person] as { role?: string; withoutSecondFactor?: boolean };
  const secondFactor = Boolean(account.role) && !account.withoutSecondFactor;
  const enter = async () => {
    await page.goto("/login" + (next ? `?next=${encodeURIComponent(next)}` : ""));
    await page.getByLabel("Email").fill(people[person].email);
    await page.getByLabel("Password", { exact: true }).fill(PASSWORD);
    await page.getByRole("button", { name: "Entrar" }).click();
    if (secondFactor) {
      await expect(page).toHaveURL(/\/verificacao/);
      await page.getByLabel("Código de 6 algarismos").fill(totp());
      await page.getByRole("button", { name: "Continuar" }).click();
      await expect(page).not.toHaveURL(/\/verificacao/);
    }
    await expect(page).not.toHaveURL(/\/login/);
  };
  await (secondFactor ? oneAtATime(person, enter) : enter());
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
