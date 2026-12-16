import { type NextRequest } from "next/server";
import { createContentSecurityPolicy } from "@/lib/security/content-security-policy";
import { updateSession } from "@/lib/supabase/proxy";

export async function middleware(request: NextRequest) {
  const nonce = btoa(crypto.randomUUID());
  const contentSecurityPolicy = createContentSecurityPolicy({
    nonce,
    supabaseUrl: process.env.NEXT_PUBLIC_SUPABASE_URL,
    development: process.env.NODE_ENV === "development",
  });

  // Next.js reads the request CSP to attach this nonce to framework scripts.
  const requestHeaders = new Headers(request.headers);
  requestHeaders.set("Content-Security-Policy", contentSecurityPolicy);
  const requestWithCsp = new NextRequest(request, { headers: requestHeaders });

  const response = await updateSession(requestWithCsp);
  response.headers.set("Content-Security-Policy", contentSecurityPolicy);
  return response;
}

export const config = {
  matcher: [
    "/((?!_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg|jpeg|gif|webp)$).*)",
  ],
};
