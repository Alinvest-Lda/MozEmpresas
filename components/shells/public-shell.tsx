import type { ReactNode } from "react";
import { Header } from "@/components/header";
import { Footer } from "@/components/footer";
export function PublicShell({children,initialSignedIn}:{children:ReactNode;initialSignedIn:boolean}) {
  return <><Header initialSignedIn={initialSignedIn}/>{children}<Footer/></>;
}
