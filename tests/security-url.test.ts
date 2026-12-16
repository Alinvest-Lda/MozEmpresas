import { describe, expect, it } from "vitest";
import { isSafeHref } from "@/lib/security/safe-href";
import { safeInternalRedirect } from "@/lib/security/redirect";

describe("safe URL validation", () => {
  it.each(["https://example.com", "http://example.com/path?q=1"]) ("accepts %s", value => {
    expect(isSafeHref(value)).toBe(true);
  });
  it.each(["javascript:alert(1)", "data:text/html,hello", "vbscript:msgbox(1)", "//evil.example", "https://user:pass@example.com", "https://example.com\\\\evil"]) ("rejects unsafe href %s", value => {
    expect(isSafeHref(value)).toBe(false);
  });
});

describe("internal redirects", () => {
  it.each(["/dashboard", "/dashboard/admin?tab=users"]) ("accepts %s", value => {
    expect(safeInternalRedirect(value)).toBe(value);
  });
  it.each(["//evil.example", "/\\\\evil.example", "/" + String.fromCharCode(9) + "//evil.example", "https://evil.example", "javascript:alert(1)"]) ("rejects %s", value => {
    expect(safeInternalRedirect(value)).toBeNull();
  });
});
