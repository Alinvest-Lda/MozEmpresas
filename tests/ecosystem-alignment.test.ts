import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { dashboardNavGroups } from "../lib/navigation/dashboard";
import { isRelationState, readableHistory, relationState } from "../lib/network/relation-states";
import { parseSkills } from "../lib/network/skills";
import { connectionHistory, suggestionReason } from "../lib/network/suggestions";
import { cleanSearchText } from "../lib/search/text";

const sources = (dir: string): string[] => readdirSync(dir).flatMap((name) => {
  const path = join(dir, name);
  return statSync(path).isDirectory() ? sources(path) : /\.tsx?$/.test(path) ? [path] : [];
});
const application = ["app", "components", "lib"].flatMap(sources).map((path) => [path, readFileSync(path, "utf8")] as const);

describe("product model", () => {
  it("has no generic CRM, sales pipeline or call to the retired partner portal", () => {
    const retired = /\bCRM\b|pipeline|partner_ad_request|partner_save_opportunity|admin_partner_access|requirePartnerAccount|current_partner_/i;
    expect(application.filter(([, text]) => retired.test(text)).map(([path]) => path)).toEqual([]);
  });

  it("offers every signed-in destination once, and each one exists", () => {
    const links = dashboardNavGroups.flatMap((group) => group.links.map(([href]) => href));
    expect(new Set(links).size).toBe(links.length);
    expect(links.filter((href) => !existsSync(join("app", href, "page.tsx")))).toEqual([]);
  });
});

describe("company relations", () => {
  it("keeps the older stages readable and accepts only the current states", () => {
    expect(["NEW", "QUALIFIED", "PROPOSAL", "CONTACTED"].map(relationState)).toEqual(Array(4).fill("CONTACTED"));
    expect(isRelationState("WON")).toBe(true);
    for (const value of ["NEW", "PROPOSAL", "toString", ""]) expect(isRelationState(value)).toBe(false);
    expect(readableHistory("Estado alterado de NEW para LOST.")).toBe("Estado alterado de Em aberto para Encerrada.");
  });
});

describe("skills", () => {
  it("are written alike in profiles and opportunities", () => {
    expect(parseSkills(' logística ,Logística,, gestão  de frota,{"x"}')).toEqual(["Logística", "Gestão de frota", "X"]);
    expect(parseSkills(Array.from({ length: 30 }, (_, i) => "c" + i).join(","))).toHaveLength(20);
  });
});

describe("public message to organisations", () => {
  it("presents collaboration through the team, never a partner that operates alone", () => {
    for (const path of ["app/page.tsx", "components/footer.tsx", "app/parceiros/page.tsx"]) {
      expect(readFileSync(path, "utf8"), path).not.toMatch(/\/ parceiro|parceiros? publicam|para parceiros|publicar e posicionar/i);
    }
    expect(readFileSync("app/page.tsx", "utf8")).toContain("sem conta própria de parceiro");
  });
});

describe("suggestions and history", () => {
  const person = { user_id: "1", full_name: "A", location: "Beira", headline: null, business_name: null, visibility: "WEB", needed_skills: ["Compras"], shared_skills: ["Logística"], same_business: true, same_location: true };
  it("gives the most useful reason", () => {
    expect(suggestionReason(person)).toBe("Tem competências que procura: Compras");
    expect(suggestionReason({ ...person, needed_skills: [] })).toBe("Competências em comum: Logística");
    expect(suggestionReason({ ...person, needed_skills: [], shared_skills: [] })).toBe("Trabalha na mesma empresa");
    expect(suggestionReason({ ...person, needed_skills: [], shared_skills: [], same_business: false })).toBe("Também em Beira");
  });
  it("tells how a connection ended", () => {
    const item = { connection_id: "1", full_name: "A", requested_by_me: true, requested_at: "2027-01-01T10:00:00Z", accepted_at: "2027-01-02T10:00:00Z", closed_at: "2027-01-03T10:00:00Z" };
    expect(connectionHistory({ ...item, outcome: "ENDED" })).toMatch(/^Pedido enviado em .* · aceite em .* · ligação terminada em /);
    expect(connectionHistory({ ...item, outcome: "DECLINED", requested_by_me: false, accepted_at: null })).toMatch(/^Pedido recebido em .* · não aceite em /);
  });
});

describe("search text", () => {
  it("cannot change the filter it is placed in", () => {
    expect(cleanSearchText(" a,b(c)%_'\"\\  d ")).toBe("a b c d");
  });
});
