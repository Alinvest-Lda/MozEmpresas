import { describe, expect, it } from "vitest";
import { createContentSecurityPolicy } from "@/lib/security/content-security-policy";

describe("content security policy", () => {
  const nonce = "0123456789abcdef0123456789abcdef";

  it("requires a valid nonce", () => {
    expect(() => createContentSecurityPolicy({ nonce: "bad" })).toThrow();
  });

  it("uses a nonce and strict-dynamic without unsafe-inline scripts", () => {
    const policy = createContentSecurityPolicy({ nonce });
    expect(policy).toContain(`'nonce-${nonce}'`);
    expect(policy).toContain("'strict-dynamic'");
    expect(policy).not.toContain("script-src 'self' 'unsafe-inline'");
    expect(policy).toContain("object-src 'none'");
    expect(policy).toContain("frame-ancestors 'none'");
  });

  it("allows only the configured Supabase HTTPS and websocket origins", () => {
    const policy = createContentSecurityPolicy({
      nonce,
      supabaseUrl: "https://project-ref.supabase.co",
    });
    expect(policy).toContain("https://project-ref.supabase.co");
    expect(policy).toContain("wss://project-ref.supabase.co");
    expect(policy).not.toContain("https://other-project.supabase.co");
  });

  it("rejects insecure non-local Supabase origins", () => {
    const policy = createContentSecurityPolicy({
      nonce,
      supabaseUrl: "http://untrusted.example",
    });
    expect(policy).not.toContain("http://untrusted.example");
  });

  it("permits localhost Supabase during local development only", () => {
    const developmentPolicy = createContentSecurityPolicy({
      nonce,
      supabaseUrl: "http://127.0.0.1:54321",
      development: true,
    });
    const productionPolicy = createContentSecurityPolicy({
      nonce,
      supabaseUrl: "http://127.0.0.1:54321",
    });
    expect(developmentPolicy).toContain("http://127.0.0.1:54321");
    expect(developmentPolicy).toContain("ws://127.0.0.1:54321");
    expect(productionPolicy).not.toContain("127.0.0.1");
  });
});
