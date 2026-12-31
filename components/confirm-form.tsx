"use client";

import type { ReactNode } from "react";

/** Form that asks for confirmation before running a server action. */
export function ConfirmForm({ action, message, className, children }: { action: (formData: FormData) => Promise<void>; message: string; className?: string; children: ReactNode }) {
  return <form action={action} className={className} onSubmit={(event) => { if (!window.confirm(message)) event.preventDefault(); }}>{children}</form>;
}
