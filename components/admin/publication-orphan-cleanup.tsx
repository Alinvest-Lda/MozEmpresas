"use client";

import { useCallback, useEffect, useState } from "react";

type Orphan = {
  storage_path: string;
  created_at: string;
  size_bytes: number | null;
};

function formatBytes(value: number | null) {
  if (value === null || !Number.isFinite(value)) return "—";
  if (value < 1024) return value + " B";
  if (value < 1024 * 1024) return (value / 1024).toFixed(1) + " KB";
  return (value / (1024 * 1024)).toFixed(1) + " MB";
}

export default function PublicationOrphanCleanup() {
  const [items, setItems] = useState<Orphan[]>([]);
  const [selected, setSelected] = useState<string[]>([]);
  const [loading, setLoading] = useState(false);
  const [cleaning, setCleaning] = useState(false);
  const [hasMore, setHasMore] = useState(false);
  const [message, setMessage] = useState("");

  const scan = useCallback(async () => {
    setLoading(true);
    setMessage("");
    try {
      const response = await fetch("/api/admin/storage/publication-orphans", { cache: "no-store" });
      const payload = await response.json();
      if (!response.ok) throw new Error(payload.error || "Não foi possível consultar o armazenamento.");
      setItems(payload.candidates ?? []);
      setHasMore(Boolean(payload.has_more));
      setSelected([]);
      setMessage(payload.candidates?.length
        ? "Foram encontrados ficheiros sem registo de publicação e com mais de 24 horas."
        : "Não foram encontrados ficheiros órfãos com mais de 24 horas.");
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "Falha na consulta do armazenamento.");
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => { void scan(); }, [scan]);

  const toggle = (path: string) => {
    setSelected((current) => current.includes(path)
      ? current.filter((item) => item !== path)
      : [...current, path]);
  };

  const clean = async () => {
    if (!selected.length || cleaning) return;
    if (!window.confirm("Eliminar definitivamente os " + selected.length + " ficheiro(s) seleccionado(s)? A operação será registada na auditoria.")) return;
    setCleaning(true);
    setMessage("");
    try {
      const response = await fetch("/api/admin/storage/publication-orphans", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ confirm: true, storage_paths: selected }),
      });
      const payload = await response.json();
      if (!response.ok) throw new Error(payload.error || "Não foi possível concluir a limpeza.");
      setMessage("Limpeza concluída: " + payload.deleted + " eliminado(s), " + payload.skipped + " ignorado(s).");
      await scan();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "Falha na limpeza dos ficheiros.");
    } finally {
      setCleaning(false);
    }
  };

  return (
    <section className="dashboard-section">
      <div className="dashboard-section-head">
        <div>
          <span className="dashboard-kicker">Integridade do armazenamento</span>
          <h2>Anexos órfãos de oportunidades</h2>
          <p>Compara os objectos do bucket de publicações com os registos da base de dados. Só apresenta ficheiros com mais de 24 horas e sem referência activa.</p>
        </div>
        <button className="btn secondary" type="button" onClick={() => void scan()} disabled={loading || cleaning}>
          {loading ? "A consultar…" : "Actualizar consulta"}
        </button>
      </div>

      {message ? <p className="notice" role="status">{message}</p> : null}
      {hasMore ? <p className="notice">A consulta atingiu o limite de 500 registos. Execute novamente depois de tratar este lote.</p> : null}

      {items.length ? (
        <>
          <div className="table-wrap">
            <table className="admin-table">
              <thead><tr><th><span className="sr-only">Seleccionar</span></th><th>Ficheiro</th><th>Data de envio</th><th>Tamanho</th></tr></thead>
              <tbody>{items.map((item) => (
                <tr key={item.storage_path}>
                  <td><input type="checkbox" checked={selected.includes(item.storage_path)} onChange={() => toggle(item.storage_path)} aria-label={"Seleccionar " + item.storage_path} /></td>
                  <td><code>{item.storage_path}</code></td>
                  <td>{new Date(item.created_at).toLocaleString("pt-MZ")}</td>
                  <td>{formatBytes(item.size_bytes)}</td>
                </tr>
              ))}</tbody>
            </table>
          </div>
          <div className="form-actions">
            <span>{selected.length} de {items.length} seleccionado(s)</span>
            <button className="btn danger" type="button" onClick={() => void clean()} disabled={!selected.length || cleaning || loading}>
              {cleaning ? "A eliminar…" : "Eliminar seleccionados"}
            </button>
          </div>
        </>
      ) : null}

      <p className="muted">A eliminação exige confirmação, volta a verificar a ausência de referências imediatamente antes da operação e fica registada na auditoria administrativa. Ficheiros recentes são sempre protegidos pela janela de segurança de 24 horas.</p>
    </section>
  );
}
