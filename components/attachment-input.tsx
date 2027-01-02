"use client";

import type { InputHTMLAttributes } from "react";
import { FileInput } from "@/components/file-input";
import { MAX_REQUEST_FILE_BYTES } from "@/lib/publications/attachment-limits";

/** File input that refuses, before sending, a selection larger than one request can carry. */
export function AttachmentInput(props: Omit<InputHTMLAttributes<HTMLInputElement>, "type" | "onChange">) {
  return <FileInput {...props} onChange={(event) => {
    const input = event.currentTarget;
    const total = Array.from(input.files ?? []).reduce((sum, file) => sum + file.size, 0);
    input.setCustomValidity(total > MAX_REQUEST_FILE_BYTES ? "Os ficheiros escolhidos somam mais de 4 MB. Reduza o tamanho ou envie-os em partes." : "");
    input.reportValidity();
  }} />;
}
