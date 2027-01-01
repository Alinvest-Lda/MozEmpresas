import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const rpc = vi.hoisted(() => vi.fn());
vi.mock("server-only", () => ({}));
vi.mock("@/lib/supabase/service-role", () => ({ createServiceRoleClient: () => ({ rpc }) }));
import { POST } from "../app/api/notificacoes/emails/route";
import { NextRequest } from "next/server";

const secret = "a".repeat(32);
const call = (token?: string) => POST(new NextRequest("https://example.test/api/notificacoes/emails", { method: "POST", headers: token ? { authorization: `Bearer ${token}` } : {} }));
const fetcher = vi.fn();

describe("notification emails", () => {
  beforeEach(() => {
    vi.stubEnv("CRON_SECRET", secret); vi.stubEnv("RESEND_API_KEY", "key"); vi.stubEnv("RESEND_FROM_EMAIL", "avisos@example.test"); vi.stubEnv("NEXT_PUBLIC_SITE_URL", "https://example.test");
    vi.stubGlobal("fetch", fetcher); rpc.mockReset(); fetcher.mockReset();
  });
  afterEach(() => { vi.unstubAllEnvs(); vi.unstubAllGlobals(); });

  it("only runs with the delivery token", async () => {
    expect((await call()).status).toBe(401);
    expect((await call("b".repeat(32))).status).toBe(401);
    vi.stubEnv("CRON_SECRET", "");
    expect((await call("")).status).toBe(401);
    expect(rpc).not.toHaveBeenCalled();
  });
  it("leaves the queue untouched while the provider is not configured", async () => {
    vi.stubEnv("RESEND_API_KEY", "");
    expect(await (await call(secret)).json()).toEqual({ configured: false, sent: 0, failed: 0 });
    expect(rpc).not.toHaveBeenCalled();
  });
  it("reports each message separately and uses a stable key per notification", async () => {
    rpc.mockImplementation(async (name: string) => name === "claim_notification_emails"
      ? { data: [{ notification_id: "n1", email: "a@example.test", title: "Um", body: "<b>x</b>" }, { notification_id: "n2", email: "b@example.test", title: "Dois", body: null }], error: null }
      : { error: null });
    fetcher.mockResolvedValueOnce(Response.json({ id: "sent" })).mockResolvedValueOnce(new Response("{}", { status: 500 }));
    expect(await (await call(secret)).json()).toEqual({ configured: true, sent: 1, failed: 1 });
    expect(fetcher.mock.calls[0][1].headers["Idempotency-Key"]).toBe("notification-n1");
    expect(JSON.parse(fetcher.mock.calls[0][1].body).html).toContain("&lt;b&gt;x");
    expect(rpc).toHaveBeenCalledWith("finish_notification_email", { p_notification_id: "n1", p_sent: true, p_error: null });
    expect(rpc).toHaveBeenCalledWith("finish_notification_email", { p_notification_id: "n2", p_sent: false, p_error: "EMAIL_PROVIDER_UNAVAILABLE" });
  });
});
