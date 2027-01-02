"use client";

import { FileInput } from "@/components/file-input";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { attachRepositoryFile } from "@/lib/repository/actions";
import { createClient } from "@/lib/supabase/client";
import styles from "@/components/operations.module.css";

const MAX_BYTES = 20 * 1024 * 1024;

export function RepositoryFileUpload({ itemId }: { itemId: string }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  async function upload(input: HTMLInputElement) {
    const file = input.files?.[0];
    if (!file) return;
    setError("");
    if (file.size > MAX_BYTES) { setError("O ficheiro excede 20 MB."); input.value = ""; return; }
    setBusy(true);
    try {
      const safeName = file.name.normalize("NFD").replace(/[^a-zA-Z0-9._-]+/g, "-").slice(-120);
      const path = `${itemId}/${crypto.randomUUID()}-${safeName}`;
      const { error: uploadError } = await createClient().storage.from("repository-files").upload(path, file, { contentType: file.type, upsert: false });
      if (uploadError) throw new Error("O ficheiro não foi aceite. Use PDF, Word, Excel, PowerPoint ou imagem.");
      const result = await attachRepositoryFile(itemId, path, file.name.slice(-200));
      if (result.error) throw new Error(result.error);
      router.refresh();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Não foi possível carregar o ficheiro.");
    } finally {
      setBusy(false);
      input.value = "";
    }
  }

  return <div className={styles.upload}>
    <label className={styles.hint}>Adicionar ficheiro (até 20 MB)<FileInput immediate disabled={busy} accept=".pdf,.doc,.docx,.xls,.xlsx,.ppt,.pptx,.jpg,.jpeg,.png,.webp" onChange={(event) => void upload(event.currentTarget)} /></label>
    {busy ? <span role="status" className={styles.hint}>A carregar…</span> : null}
    {error ? <span role="alert" className={styles.error}>{error}</span> : null}
  </div>;
}
