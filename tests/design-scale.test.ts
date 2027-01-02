import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

function styleSheets(directory: string): string[] {
  return readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
    const path = join(directory, entry.name);
    return entry.isDirectory() ? styleSheets(path) : entry.name.endsWith(".css") ? [path] : [];
  });
}

const sheets = ["app", "components"].flatMap(styleSheets).filter((path) => !path.endsWith("tokens.css")).map((path) => [path, readFileSync(path, "utf8")] as const);

describe("one scale for text and controls", () => {
  it("keeps heading sizes in the tokens", () => {
    for (const [path, css] of sheets) {
      const fixed = [...css.matchAll(/([^{}]*\bh[12])\s*\{[^{}]*font-size:\s*(?:clamp\(|(?:2[4-9]|[3-9]\d)px)/g)].map((match) => match[1].trim());
      expect(fixed, path).toEqual([]);
    }
  });

  it("positions the navigation and the private frame in one file", () => {
    for (const [path, css] of sheets) {
      // Names inside a CSS module belong to that module alone.
      if (path.endsWith("workspace.css") || path.endsWith(".module.css")) continue;
      expect([...css.matchAll(/(?:^|[},])\s*(\.nav a|\.topbar|\.dashboard-sidebar|\.dashboard-main|\.dashboard-nav-link)\s*\{/g)].map((match) => match[1]), path).toEqual([]);
    }
  });
});
