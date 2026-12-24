import { NextResponse } from "next/server";

export const runtime = "nodejs";

export async function POST() {
  return NextResponse.json(
    { error: "O portal externo de parceiros foi descontinuado. Contacte a equipa MozEmpresas para assistência." },
    { status: 410 },
  );
}
