type Email = { to: string[]; subject: string; html: string; text?: string; replyTo?: string; idempotencyKey: string };

export function isEmailConfigured(): boolean {
  return resendReady() || smtpReady();
}

const resendReady = () => Boolean(process.env.RESEND_API_KEY && process.env.RESEND_FROM_EMAIL);
const smtpReady = () => Boolean(process.env.SMTP_USER && process.env.SMTP_PASSWORD);

/** An ordinary mailbox, such as Gmail with an app password. Used while there is no sending domain. */
async function deliverBySmtp(message: Email): Promise<string> {
  const user = process.env.SMTP_USER!;
  const { createTransport } = await import("nodemailer");
  const transport = createTransport({
    host: process.env.SMTP_HOST || "smtp.gmail.com", port: 465, secure: true,
    // Google shows app passwords in groups separated by spaces.
    auth: { user, pass: process.env.SMTP_PASSWORD!.replace(/\s/g, "") },
    connectionTimeout: 10_000, greetingTimeout: 10_000, socketTimeout: 10_000,
    disableFileAccess: true, disableUrlAccess: true,
  });
  try {
    const result = await transport.sendMail({
      from: { name: "MozEmpresas", address: user }, to: message.to, subject: message.subject,
      html: message.html, text: message.text, replyTo: message.replyTo,
      messageId: `<${message.idempotencyKey.replace(/[^A-Za-z0-9-]/g, "-")}@${user.split("@")[1]}>`,
    });
    return result.messageId;
  } catch {
    // The provider's answer can contain the mailbox and the recipient.
    throw new Error("EMAIL_PROVIDER_UNAVAILABLE");
  } finally {
    transport.close();
  }
}

async function deliver(message: Email): Promise<string> {
  if (!resendReady() && smtpReady()) return deliverBySmtp(message);
  const apiKey = process.env.RESEND_API_KEY;
  const from = process.env.RESEND_FROM_EMAIL;
  if (!apiKey || !from) throw new Error("EMAIL_PROVIDER_NOT_CONFIGURED");
  const response = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { "Authorization": `Bearer ${apiKey}`, "Content-Type": "application/json", "Idempotency-Key": message.idempotencyKey },
    body: JSON.stringify({
      from, to: message.to, subject: message.subject, html: message.html,
      ...(message.text ? { text: message.text } : {}),
      ...(message.replyTo ? { reply_to: message.replyTo } : {}),
    }),
    cache: "no-store",
    signal: AbortSignal.timeout(10_000),
  });
  const result = await response.json().catch(() => null) as { id?: string } | null;
  if (!response.ok || !result?.id) throw new Error("EMAIL_PROVIDER_UNAVAILABLE");
  return result.id;
}

export async function sendPartnerReportEmail(message: { to: string[]; subject: string; html: string; idempotencyKey: string }): Promise<string> {
  return deliver(message);
}

export function escapeHtml(value: string): string {
  return value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");
}

/** Plain message with an optional button. All caller text is escaped before reaching the HTML body. */
export async function sendTransactionalEmail(message: {
  to: string;
  subject: string;
  body: string;
  action?: { label: string; url: string };
  replyTo?: string;
  idempotencyKey: string;
}): Promise<string> {
  const paragraphs = message.body.split(/\n{2,}/).map((part) => `<p>${escapeHtml(part).replace(/\n/g, "<br>")}</p>`).join("");
  const action = message.action
    ? `<p><a href="${escapeHtml(message.action.url)}">${escapeHtml(message.action.label)}</a></p><p>${escapeHtml(message.action.url)}</p>`
    : "";
  return deliver({
    to: [message.to],
    subject: message.subject.replace(/[\r\n]+/g, " ").slice(0, 200),
    html: `<div style="font-family:Arial,sans-serif;line-height:1.6;color:#172321">${paragraphs}${action}<p>MozEmpresas</p></div>`,
    text: [message.body, message.action ? `${message.action.label}: ${message.action.url}` : "", "MozEmpresas"].filter(Boolean).join("\n\n"),
    replyTo: message.replyTo,
    idempotencyKey: message.idempotencyKey,
  });
}
