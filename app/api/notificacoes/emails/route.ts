import { createHash, timingSafeEqual } from "node:crypto";
import { NextResponse, type NextRequest } from "next/server";
import { deliverNotificationEmails } from "@/lib/notifications/email-delivery";

export const dynamic = "force-dynamic";
export const maxDuration = 60;

const digest = (value: string) => createHash("sha256").update(value).digest();

/** Called by the database every five minutes and, as a fallback, once a day by the hosting schedule. */
async function run(request: NextRequest) {
  const secret = process.env.CRON_SECRET;
  const given = request.headers.get("authorization") ?? "";
  if (!secret || secret.length < 24 || !timingSafeEqual(digest(given), digest(`Bearer ${secret}`))) {
    return NextResponse.json({ error: "UNAUTHORIZED" }, { status: 401, headers: { "cache-control": "no-store" } });
  }
  try {
    return NextResponse.json(await deliverNotificationEmails(), { headers: { "cache-control": "no-store" } });
  } catch {
    return NextResponse.json({ error: "QUEUE_UNAVAILABLE" }, { status: 503, headers: { "cache-control": "no-store" } });
  }
}

export { run as GET, run as POST };
