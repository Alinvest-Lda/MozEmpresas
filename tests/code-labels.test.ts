import { describe, expect, it } from "vitest";
import { codeLabel } from "@/lib/ui/labels";

describe("codeLabel", () => {
  it("shows Portuguese wording for stored codes, whatever their case", () => {
    expect(codeLabel("PENDING_PAYMENT")).toBe("A aguardar pagamento");
    expect(codeLabel("Completed")).toBe("Concluído");
    expect(codeLabel("owner")).toBe("Proprietário");
  });
  it("never shows an underscored code and leaves other text alone", () => {
    expect(codeLabel("SOMETHING_NEW")).toBe("Something new");
    expect(codeLabel("PAR-2026-001")).toBe("PAR-2026-001");
    expect(codeLabel(null)).toBe("—");
  });
});
