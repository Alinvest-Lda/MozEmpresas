import { type EmailOtpType } from "@supabase/supabase-js";
import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";

function safeDestination(value: string | null) {
  return value === "/redefinir-password" ? value : "/dashboard?confirmed=1";
}

export async function GET(request: NextRequest) {
  const url = new URL(request.url);
  const tokenHash = url.searchParams.get("token_hash");
  const requestedType = url.searchParams.get("type") || "email";
  const allowedTypes = new Set<EmailOtpType>(["signup", "email", "recovery"]);
  if (tokenHash && !allowedTypes.has(requestedType as EmailOtpType)) {
    return NextResponse.redirect(new URL("/login?confirmed=error", url));
  }
  const type = requestedType as EmailOtpType;
  const code = url.searchParams.get("code");
  const destination = safeDestination(url.searchParams.get("next"));

  const supabase = await createClient();
  let error: { message?: string } | null = null;

  if (tokenHash) {
    error = (await supabase.auth.verifyOtp({ token_hash: tokenHash, type })).error;
  } else if (code) {
    error = (await supabase.auth.exchangeCodeForSession(code)).error;
  } else {
    error = { message: "Missing confirmation token." };
  }

  if (error) {
    return NextResponse.redirect(new URL("/login?confirmed=error", url));
  }

  return NextResponse.redirect(new URL(destination, url));
}
