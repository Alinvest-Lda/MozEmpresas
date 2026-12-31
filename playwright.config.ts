import { defineConfig, devices } from "@playwright/test";
import { existsSync, readFileSync } from "node:fs";

// Written by e2e/stack.sh. The tests never run against a hosted project.
const environment: Record<string, string> = {};
if (existsSync("e2e/.env")) for (const line of readFileSync("e2e/.env", "utf8").split("\n")) {
  const separator = line.indexOf("=");
  if (separator > 0) environment[line.slice(0, separator)] = line.slice(separator + 1);
}
Object.assign(process.env, environment);

export default defineConfig({
  testDir: "e2e/tests",
  globalSetup: "./e2e/seed.ts",
  outputDir: "test-results",
  timeout: 45_000,
  expect: { timeout: 10_000 },
  workers: 4,
  retries: 0,
  forbidOnly: Boolean(process.env.CI),
  reporter: process.env.CI ? [["list"], ["github"]] : [["list"]],
  use: { actionTimeout: 10_000, ...devices["Desktop Chrome"], baseURL: environment.NEXT_PUBLIC_SITE_URL, locale: "pt-MZ", timezoneId: "Africa/Maputo", screenshot: "only-on-failure" },
  webServer: {
    command: "npx next start -H 127.0.0.1 -p 3100",
    url: "http://127.0.0.1:3100/termos",
    env: environment,
    reuseExistingServer: false,
  },
});
