import { describe, expect, it } from "vitest";
import { allRows, exportPeriod, toCsv } from "../lib/finance/csv";

describe("financial export", () => {
  it("neutralises formulas and keeps accents, quotes and decimals readable", () => {
    const csv = toCsv(["Nome", "Valor"], [["=HYPERLINK(\"x\")", 1200.5], [" +258", -3], ["Açúcar; Lda", null], ["linha\nnova", 0]]);
    expect(csv).toBe("\uFEFFNome;Valor\r\n\"'=HYPERLINK(\"\"x\"\")\";1200,5\r\n' +258;-3\r\n\"Açúcar; Lda\";\r\nlinha nova;0\r\n");
  });
  it("reads the period in Maputo time and rejects impossible ones", () => {
    const now = new Date("2026-12-31T23:30:00Z");
    expect(exportPeriod("2026-03-01", "2026-03-31", now)).toEqual({ from: "2026-02-28T22:00:00.000Z", to: "2026-03-31T21:59:59.999Z" });
    expect(exportPeriod(null, "", now)).toEqual({ from: "2026-12-31T22:00:00.000Z", to: "2027-01-01T21:59:59.999Z" });
    for (const [from, to] of [["2026-04-01", "2026-03-01"], ["ontem", "2026-03-01"], ["2026-13-01", "2026-12-01"]]) expect(exportPeriod(from, to, now)).toBeNull();
  });
  it("never returns a partial file", async () => {
    const source = Array.from({ length: 2500 }, (_, index) => index);
    expect(await allRows(async (first, last) => ({ data: source.slice(first, last + 1), error: null }))).toHaveLength(2500);
    await expect(allRows(async () => ({ data: null, error: new Error("x") }))).rejects.toThrow("EXPORT_QUERY_FAILED");
    await expect(allRows(async () => ({ data: source.slice(0, 1000), error: null }), 2000)).rejects.toThrow("EXPORT_TOO_LARGE");
  });
});
