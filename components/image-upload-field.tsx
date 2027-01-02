"use client";

import { useId, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { FileInput } from "@/components/file-input";
import styles from "@/components/operations.module.css";

const MAX_BYTES = 5 * 1024 * 1024;
const extensions: Record<string, string> = { "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp" };

/** Uploads an image to the account's own folder and submits its public address under `name`. */
export function ImageUploadField({ name, label, defaultValue = "" }: { name: string; label: string; defaultValue?: string }) {
  const id = useId();
  const [url, setUrl] = useState(defaultValue);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  async function upload(input: HTMLInputElement) {
    const file = input.files?.[0];
    if (!file) return;
    setError("");
    const extension = extensions[file.type];
    if (!extension || file.size > MAX_BYTES) {
      setError("Use uma imagem JPG, PNG ou WEBP até 5 MB.");
      input.value = "";
      return;
    }
    setBusy(true);
    try {
      const supabase = createClient();
      const { data: { user } } = await supabase.auth.getUser();
      if (!user) throw new Error("session");
      const path = `${user.id}/${crypto.randomUUID()}.${extension}`;
      const { error: uploadError } = await supabase.storage.from("business-media").upload(path, file, { contentType: file.type, upsert: false });
      if (uploadError) throw uploadError;
      setUrl(supabase.storage.from("business-media").getPublicUrl(path).data.publicUrl);
    } catch {
      setError("Não foi possível carregar a imagem. Tente novamente.");
    } finally {
      setBusy(false);
      input.value = "";
    }
  }

  return <div className={"field " + styles.upload}>
    <label htmlFor={id}>{label}</label>
    {/* eslint-disable-next-line @next/next/no-img-element -- hosts are chosen by the company */}
    {url ? <img src={url} alt="" /> : null}
    <input type="hidden" name={name} value={url} />
    <FileInput immediate id={id} accept="image/jpeg,image/png,image/webp" disabled={busy} onChange={(event) => void upload(event.currentTarget)} />
    {busy ? <small role="status">A carregar…</small> : url ? <button type="button" className="text-link" onClick={() => setUrl("")}>Remover imagem</button> : <small>JPG, PNG ou WEBP, até 5 MB.</small>}
    {url && url !== defaultValue && !busy ? <small role="status">Guarde o formulário para aplicar a imagem.</small> : null}
    {error ? <small role="alert" className={styles.error}>{error}</small> : null}
  </div>;
}
