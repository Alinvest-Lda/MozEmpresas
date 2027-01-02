import { afterEach, describe, expect, it, vi } from "vitest";

const sendMail = vi.hoisted(() => vi.fn());
const createTransport = vi.hoisted(() => vi.fn(() => ({ sendMail, close: vi.fn() })));
vi.mock("nodemailer", () => ({ createTransport }));
import { isEmailConfigured, sendTransactionalEmail } from "../lib/email/resend";

const message = { to: "cliente@example.test", subject: "Aviso", body: "Texto", idempotencyKey: "notification-1" };

describe("email through an ordinary mailbox", () => {
  afterEach(() => vi.unstubAllEnvs());
  it("sends from the mailbox with the app password when no sending domain exists", async () => {
    vi.stubEnv("RESEND_API_KEY", ""); vi.stubEnv("SMTP_USER", "avisos@example.test"); vi.stubEnv("SMTP_PASSWORD", "abcd efgh ijkl mnop");
    sendMail.mockResolvedValueOnce({ messageId: "sent" });
    expect(isEmailConfigured()).toBe(true);
    expect(await sendTransactionalEmail(message)).toBe("sent");
    expect(createTransport).toHaveBeenCalledWith(expect.objectContaining({ secure: true, auth: { user: "avisos@example.test", pass: "abcdefghijklmnop" } }));
    expect(sendMail).toHaveBeenCalledWith(expect.objectContaining({ to: ["cliente@example.test"], from: { name: "MozEmpresas", address: "avisos@example.test" }, messageId: "<notification-1@example.test>" }));
    sendMail.mockRejectedValueOnce(new Error("535 avisos@example.test rejected"));
    await expect(sendTransactionalEmail(message)).rejects.toThrow(/^EMAIL_PROVIDER_UNAVAILABLE$/);
  });
  it("needs both the mailbox and its password", () => {
    vi.stubEnv("RESEND_API_KEY", ""); vi.stubEnv("SMTP_USER", "avisos@example.test"); vi.stubEnv("SMTP_PASSWORD", "");
    expect(isEmailConfigured()).toBe(false);
  });
});
