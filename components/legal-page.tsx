import type { ReactNode } from "react";
import { LEGAL_TEXTS_APPROVED, LEGAL_TEXTS_DATE } from "@/lib/legal/status";
import styles from "@/components/operations.module.css";

export function LegalPage({ title, children }: { title: string; children: ReactNode }) {
  return <main className="page"><div className="container"><article className={styles.legal}>
    <header><span className="eyebrow">MozEmpresas</span><h1>{title}</h1></header>
    <p>{LEGAL_TEXTS_APPROVED ? `Em vigor desde ${LEGAL_TEXTS_DATE}.` : `Versão preliminar de ${LEGAL_TEXTS_DATE}.`}</p>
    {LEGAL_TEXTS_APPROVED ? null : <p className="notice" role="note"><strong>Texto sujeito a aprovação da ALINVEST.</strong> Descreve o funcionamento actual do portal e pode mudar antes da versão definitiva.</p>}
    {children}
  </article></div></main>;
}
