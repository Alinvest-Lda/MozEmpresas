import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const surfaces = [
  { path: "app/page.tsx", surface: "HOME" },
  { path: "app/empresas/page.tsx", surface: "DIRECTORY" },
  { path: "app/marketplace/page.tsx", surface: "MARKETPLACE" },
  { path: "app/oportunidades/page.tsx", surface: "OPPORTUNITIES" },
] as const;

describe("B6.3 canonical public advertising surfaces", () => {
  it.each(surfaces)("keeps $surface placements on its canonical public page", ({ path, surface }) => {
    const page = readFileSync(path, "utf8");
    expect(page).toMatch(/import\\s*\\{\\s*PublicAd\\s*\\}\\s*from\\s*["\']@\\/components\\/public-ad["\']/);
    expect(page).toContain(`<PublicAd surface="${surface}"`);
    expect(page).toMatch(new RegExp(`<PublicAd surface="${surface}" slot="(BILLBOARD|HERO)"`));
  });

  it("keeps public ad creatives and destinations guarded with a visual fallback", () => {
    const component = readFileSync("components/public-ad.tsx", "utf8");
    expect(component).toContain("safeHref(ad.image_url)");
    expect(component).toContain("safeHref(ad.target_url)");
    expect(component).toContain("public-ad-billboard-image-fallback");
    expect(component).toContain("<span>PUBLICIDADE</span>");
    expect(component).toContain('eventType:"CLICK"');
  });

  it("does not make public page rendering depend on ad availability", () => {
    const component = readFileSync("components/public-ad.tsx", "utf8");
    expect(component).toContain("if(!key)return");
    expect(component).toContain(".catch(()=>{})");
    expect(component).toContain("if(!ad)return null");
  });
});
