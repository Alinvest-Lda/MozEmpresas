"use client";

import Link from "next/link";
import { useState, type ReactNode } from "react";
import { searchRecommenders, type RecommendationResult } from "@/lib/businesses/recommendation-actions";
import styles from "@/components/operations.module.css";

/** Runs an action and keeps its outcome on screen, including links that are shown only once. */
export function RecommendationForm({ action, submitLabel, primary = false, children }: { action: (formData: FormData) => Promise<RecommendationResult>; submitLabel: string; primary?: boolean; children: ReactNode }) {
  const [busy, setBusy] = useState(false);
  const [result, setResult] = useState<RecommendationResult>({});
  const [copied, setCopied] = useState(false);
  async function run(form: HTMLFormElement) {
    setBusy(true); setResult({}); setCopied(false);
    try {
      const outcome = await action(new FormData(form));
      setResult(outcome);
      if (!outcome.error) form.reset();
    } catch {
      setResult({ error: "Não foi possível confirmar o resultado. Actualize a página antes de repetir." });
    } finally {
      setBusy(false);
    }
  }
  return <form className={styles.form} onSubmit={(event) => { event.preventDefault(); void run(event.currentTarget); }}>
    {children}
    {result.error ? <p role="alert" className={`${styles.error} ${styles.wide}`}>{result.error}</p> : null}
    {result.message ? <div role="status" className={styles.wide}><p className="account-success">{result.message}{result.href ? <> <Link href={result.href}>Continuar</Link></> : null}</p>
      {result.link ? <div className={styles.actions}><code style={{ overflowWrap: "anywhere" }}>{result.link}</code><button className="btn" type="button" onClick={() => { void navigator.clipboard.writeText(result.link!).then(() => setCopied(true)); }}>{copied ? "Copiada" : "Copiar ligação"}</button></div> : null}</div> : null}
    <div className={styles.actions}><button className={primary ? "btn primary" : "btn"} type="submit" disabled={busy}>{busy ? "A processar…" : submitLabel}</button></div>
  </form>;
}

/** Finds a registered company by name, or falls back to an email invitation. */
export function RecommenderPicker({ businessId }: { businessId: string }) {
  const [term, setTerm] = useState("");
  const [options, setOptions] = useState<{ id: string; name: string; location: string | null }[] | null>(null);
  const [selected, setSelected] = useState("");
  const [busy, setBusy] = useState(false);
  async function search() {
    setBusy(true);
    try { setOptions(await searchRecommenders(term, businessId)); setSelected(""); } catch { setOptions([]); } finally { setBusy(false); }
  }
  return <>
    <label>Procurar empresa registada<input value={term} maxLength={80} placeholder="Nome da empresa" onChange={(event) => setTerm(event.target.value)} onKeyDown={(event) => { if (event.key === "Enter") { event.preventDefault(); void search(); } }} /></label>
    <div><button className="btn" type="button" disabled={busy || term.trim().length < 2} onClick={() => void search()}>{busy ? "A procurar…" : "Procurar"}</button></div>
    {options?.length ? <label className={styles.wide}>Empresa cliente<select name="recommenderBusinessId" value={selected} onChange={(event) => setSelected(event.target.value)}><option value="">Nenhuma destas; convidar por email</option>{options.map((item) => <option key={item.id} value={item.id}>{item.name}{item.location ? ` · ${item.location}` : ""}</option>)}</select></label> : options ? <p role="status" className={`${styles.hint} ${styles.wide}`}>Nenhuma empresa encontrada. Pode convidá-la por email.</p> : null}
    {selected ? null : <label className={styles.wide}>Email da empresa a convidar<input type="email" name="invitedEmail" maxLength={320} placeholder="nome@empresa.co.mz" required /></label>}
  </>;
}
