"use client";

import { FileInput } from "@/components/file-input";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { attachTrustDocument, removeTrustDocument, type TrustCertificate } from "@/lib/businesses/trust-actions";
import { MAX_TRUST_FILE_BYTES, trustFileAccept, trustFilePath } from "@/lib/businesses/trust";
import { createClient } from "@/lib/supabase/client";
import styles from "@/components/operations.module.css";

export type TrustItemOption = { id: string; label: string };
export type TrustArchiveFile = { storage_path: string; file_name: string };

export function TrustDocumentUpload({ requestId, businessId, items = [], archive = [], certificates = false, deliverable = false }: {
  requestId: string; businessId: string; items?: TrustItemOption[]; archive?: TrustArchiveFile[]; certificates?: boolean; deliverable?: boolean;
}) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [reuse, setReuse] = useState("");
  const [isCertificate, setIsCertificate] = useState(false);

  async function submit(form: HTMLFormElement) {
    const data = new FormData(form);
    const value = (name: string) => String(data.get(name) ?? "").trim();
    const file = data.get("file");
    setError("");
    const existing = archive.find((item) => item.storage_path === reuse);
    if (!existing && (!(file instanceof File) || !file.size)) { setError("Escolha um ficheiro."); return; }
    if (!existing && (file as File).size > MAX_TRUST_FILE_BYTES) { setError("O ficheiro excede 20 MB."); return; }
    const certificate: TrustCertificate | null = isCertificate
      ? { issuer: value("issuer"), reference: value("certificateReference"), scope: value("certificateScope"), issued_on: value("issuedOn"), expires_on: value("expiresOn") } : null;
    setBusy(true);
    try {
      let path = existing?.storage_path ?? "";
      let name = existing?.file_name ?? "";
      if (!existing) {
        const upload = file as File;
        name = upload.name;
        path = trustFilePath(businessId, upload.name, deliverable, crypto.randomUUID());
        const { error: uploadError } = await createClient().storage.from("business-trust").upload(path, upload, { contentType: upload.type || undefined, upsert: false });
        if (uploadError) throw new Error("O ficheiro não foi aceite. Use PDF, Word, Excel, imagem ou ZIP até 20 MB.");
      }
      const result = await attachTrustDocument({ requestId, storagePath: path, fileName: name, itemId: value("itemId") || null, certificate, uploaded: !existing });
      if (result.error) throw new Error(result.error);
      form.reset();
      setReuse("");
      setIsCertificate(false);
      router.refresh();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Não foi possível carregar o documento.");
    } finally {
      setBusy(false);
    }
  }

  return <form className={styles.form} onSubmit={(event) => { event.preventDefault(); void submit(event.currentTarget); }}>
    {archive.length ? <label className={styles.wide}>Origem<select value={reuse} onChange={(event) => setReuse(event.target.value)}><option value="">Carregar um ficheiro novo</option>{archive.map((item) => <option key={item.storage_path} value={item.storage_path}>Já enviado: {item.file_name}</option>)}</select></label> : null}
    {reuse ? null : <label className={items.length ? undefined : styles.wide}>Ficheiro (até 20 MB)<FileInput name="file" accept={trustFileAccept} required /></label>}
    {items.length ? <label>Documento da lista<select name="itemId" defaultValue=""><option value="">Outro documento</option>{items.map((item) => <option key={item.id} value={item.id}>{item.label}</option>)}</select></label> : null}
    {certificates ? <label className={styles.wide}>Tipo<select value={isCertificate ? "certificate" : "document"} onChange={(event) => setIsCertificate(event.target.value === "certificate")}><option value="document">Documento legal ou outro</option><option value="certificate">Certificado de mercado (ex.: ISO)</option></select></label> : null}
    {isCertificate ? <>
      <label>Entidade emissora<input name="issuer" required minLength={2} maxLength={200} /></label>
      <label>Número ou referência<input name="certificateReference" required maxLength={120} /></label>
      <label className={styles.wide}>Âmbito certificado<input name="certificateScope" required minLength={3} maxLength={500} /></label>
      <label>Data de emissão<input name="issuedOn" type="date" required /></label>
      <label>Data de validade (se existir)<input name="expiresOn" type="date" /></label>
    </> : null}
    {error ? <p role="alert" className={`${styles.error} ${styles.wide}`}>{error}</p> : null}
    <div className={styles.actions}><button className="btn" type="submit" disabled={busy}>{busy ? "A carregar…" : deliverable ? "Juntar ao dossier" : "Juntar documento"}</button></div>
  </form>;
}

export function TrustDocumentRemove({ documentId, requestId, fileName }: { documentId: string; requestId: string; fileName: string }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  return <>
    <button className="btn" type="button" disabled={busy} aria-label={`Remover ${fileName}`} onClick={async () => {
      if (!window.confirm(`Remover ${fileName} deste pedido?`)) return;
      setBusy(true); setError("");
      const result = await removeTrustDocument(documentId, requestId);
      setBusy(false);
      if (result.error) setError(result.error); else router.refresh();
    }}>Remover</button>
    {error ? <span role="alert" className={styles.error}>{error}</span> : null}
  </>;
}
