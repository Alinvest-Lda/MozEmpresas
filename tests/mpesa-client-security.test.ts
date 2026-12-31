import { describe, expect, it } from "vitest";
import { createMpesaClient, type MpesaConfig } from "@/lib/payments/mpesa-client";

const baseConfig: MpesaConfig = {
  apiKey: "a".repeat(32),
  publicKey: "unused-in-client-construction",
  baseUrl: "https://api.vm.co.mz",
  origin: "mozempresas",
  c2bPort: "18352",
  statusPort: "18353",
  serviceProviderCode: "123456",
  c2bPath: "/ipg/v1x/c2bPayment/singleStage/",
  statusPath: "/ipg/v1x/queryTransactionStatus/",
  environment: "production",
};

describe("M-Pesa gateway allowlist", () => {
  it("accepts the official production gateway", () => {
    expect(() => createMpesaClient(baseConfig)).not.toThrow();
  });

  it("rejects an arbitrary HTTPS host in production", () => {
    expect(() => createMpesaClient({
      ...baseConfig,
      baseUrl: "https://attacker.example",
    })).toThrow(/Production gateway host or protocol/);
  });

  it("rejects HTTP in production", () => {
    expect(() => createMpesaClient({
      ...baseConfig,
      baseUrl: "http://api.vm.co.mz",
    })).toThrow(/Production gateway host or protocol/);
  });

  it("rejects URL credentials", () => {
    expect(() => createMpesaClient({
      ...baseConfig,
      baseUrl: "https://user:secret@api.vm.co.mz",
    })).toThrow(/must not contain credentials/);
  });

  it("accepts the official HTTPS sandbox host", () => {
    expect(() => createMpesaClient({
      ...baseConfig,
      environment: "sandbox",
      baseUrl: "https://api.sandbox.vm.co.mz",
    })).not.toThrow();
  });

  it("rejects non-Vodacom sandbox hosts", () => {
    expect(() => createMpesaClient({
      ...baseConfig,
      environment: "sandbox",
      baseUrl: "https://attacker.example",
    })).toThrow(/Sandbox gateway host is invalid/);
  });
});
