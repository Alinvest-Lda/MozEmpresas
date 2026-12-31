import { TrustDocumentRemove } from "@/components/trust-documents";
import { dateLabel } from "@/lib/businesses/trust";
import styles from "@/components/operations.module.css";

export type TrustDocument = {
  id: string; item_id: string | null; deliverable: boolean; storage_path: string; file_name: string; created_at: string;
  certificate_issuer: string | null; certificate_reference: string | null; certificate_scope: string | null; certificate_issued_on: string | null; certificate_expires_on: string | null;
};
export const trustDocumentColumns = "id,item_id,deliverable,storage_path,file_name,created_at,certificate_issuer,certificate_reference,certificate_scope,certificate_issued_on,certificate_expires_on";
export type TrustItem = { id: string; label: string; not_applicable: boolean };

export function TrustDocumentList({ documents, requestId, removable, empty }: { documents: TrustDocument[]; requestId: string; removable: boolean; empty: string }) {
  if (!documents.length) return <p className={styles.hint}>{empty}</p>;
  return <div className={styles.list}>{documents.map((document) => <div className={styles.itemHead} key={document.id}>
    <div>
      {/* A plain link: opening is recorded, so it must not be prefetched. */}
      <a className="text-link" href={"/api/documentos-confianca/" + document.id} target="_blank" rel="noreferrer">{document.file_name}</a>
      <div className={styles.meta}><span>Enviado em {dateLabel(document.created_at, true)}</span>{document.certificate_issuer ? <span>Certificado {document.certificate_reference} · {document.certificate_issuer} · {document.certificate_scope} · emitido em {dateLabel(document.certificate_issued_on)}{document.certificate_expires_on ? ` · válido até ${dateLabel(document.certificate_expires_on)}` : " · sem data de validade"}</span> : null}</div>
    </div>
    {removable ? <TrustDocumentRemove documentId={document.id} requestId={requestId} fileName={document.file_name} /> : null}
  </div>)}</div>;
}

export const itemState = (item: TrustItem, documents: TrustDocument[]) =>
  item.not_applicable ? "Não aplicável" : documents.some((document) => document.item_id === item.id) ? "Enviado" : "Em falta";
