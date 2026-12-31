export const dynamic = "force-dynamic";

import Link from "next/link";
import { redirect } from "next/navigation";
import { RepositoryFileUpload } from "@/components/admin/repository-file-upload";
import { getPlatformPermissionContext } from "@/lib/auth/platform-permissions";
import { removeRepositoryFile, saveRepositoryItem } from "@/lib/repository/actions";
import { repositoryTypeLabels } from "@/lib/repository/types";
import styles from "@/components/operations.module.css";

type Item = { id: string; title: string; slug: string; description: string | null; item_type: string; is_public: boolean; updated_at: string; repository_files: { id: string; file_name: string; size_bytes: number | null }[] };
const messages: Record<string, string> = {
  success: "Recurso guardado.", removed: "Ficheiro removido.",
  invalid: "Verifique o título, o tipo e a justificação (mínimo 8 caracteres).",
  error: "Não foi possível concluir a operação. Tente novamente.",
};
const pageSize = 30;

function ItemFields({ item }: { item?: Item }) {
  return <>
    {item ? <input type="hidden" name="id" value={item.id} /> : null}
    <label>Título<input name="title" required minLength={3} maxLength={180} defaultValue={item?.title} /></label>
    <label>Tipo<select name="type" defaultValue={item?.item_type ?? "GUIDE"}>{Object.entries(repositoryTypeLabels).map(([value, label]) => <option key={value} value={value}>{label}</option>)}</select></label>
    <label className={styles.wide}>Descrição<textarea name="description" maxLength={8000} defaultValue={item?.description ?? ""} /></label>
    <label>Visibilidade<select name="is_public" defaultValue={item?.is_public ? "true" : "false"}><option value="false">Rascunho</option><option value="true">Publicado</option></select></label>
    <label>Justificação<input name="reason" required minLength={8} maxLength={500} placeholder="Motivo da alteração" /></label>
  </>;
}

export default async function RepositoryAdminPage({ searchParams }: { searchParams?: Promise<{ result?: string; pagina?: string }> }) {
  const params = searchParams ? await searchParams : {};
  const { supabase, authorized } = await getPlatformPermissionContext("content.manage");
  if (!authorized) redirect("/dashboard/admin");
  const page = Math.max(1, Math.min(10000, Number.parseInt(params.pagina ?? "1", 10) || 1));
  const { data, count, error } = await supabase.from("repository_items").select("id,title,slug,description,item_type,is_public,updated_at,repository_files(id,file_name,size_bytes)", { count: "exact" }).order("updated_at", { ascending: false }).range((page - 1) * pageSize, page * pageSize - 1);
  const items = (data ?? []) as Item[];
  const pageCount = Math.max(1, Math.ceil((count ?? 0) / pageSize));
  const notice = params.result ? messages[params.result] : null;
  const success = ["success", "removed"].includes(params.result ?? "");

  return <main className="dashboard-main admin-workspace"><div className="dashboard-content">
    <header className="dashboard-topbar"><div className="dashboard-welcome"><span className="dashboard-kicker">Conteúdo</span><h1>Repositório</h1><p>Guias, modelos e documentos publicados pela equipa. Crie o recurso, junte os ficheiros e publique quando estiver pronto.</p></div><Link className="btn" href="/repositorio">Ver página pública</Link></header>
    {notice ? <p role={success ? "status" : "alert"} className={success ? "account-success" : "form-error"}>{notice}</p> : null}
    <section className={styles.panel}><details className={styles.details}><summary>Adicionar recurso</summary><form action={saveRepositoryItem} className={styles.form}><ItemFields /><div className={styles.actions}><button className="btn primary" type="submit">Criar recurso</button></div></form></details></section>
    <section className={styles.panel} aria-label="Recursos">
      {error ? <p role="alert">Não foi possível carregar os recursos. A lista não deve ser entendida como vazia.</p> : items.length ? <div className={styles.list}>{items.map((item) => <article className={styles.item} key={item.id}>
        <div className={styles.itemHead}><div><h3>{item.title}</h3><small>{repositoryTypeLabels[item.item_type] ?? item.item_type} · actualizado em {new Date(item.updated_at).toLocaleDateString("pt-MZ")}</small></div><span className={styles.status} data-tone={item.is_public ? "success" : undefined}>{item.is_public ? "Publicado" : "Rascunho"}</span></div>
        {item.repository_files.length ? item.repository_files.map((file) => <form action={removeRepositoryFile} className={styles.itemHead} key={file.id}><input type="hidden" name="file_id" value={file.id} /><span>{file.file_name}{file.size_bytes ? ` · ${Math.max(1, Math.round(file.size_bytes / 1024)).toLocaleString("pt-MZ")} KB` : ""}</span><button className="btn" type="submit">Remover ficheiro</button></form>) : <p className={styles.hint}>Sem ficheiros.</p>}
        <RepositoryFileUpload itemId={item.id} />
        <details className={styles.details}><summary>Editar</summary><form action={saveRepositoryItem} className={styles.form}><ItemFields item={item} /><div className={styles.actions}><button className="btn primary" type="submit">Guardar</button></div></form></details>
      </article>)}</div> : <p>Ainda não existem recursos.</p>}
      {pageCount > 1 ? <nav className={styles.pagination} aria-label="Paginação"><span>Página {page} de {pageCount}</span><div>{page > 1 ? <Link className="btn" href={"?pagina=" + (page - 1)}>Anterior</Link> : null}{page < pageCount ? <Link className="btn" href={"?pagina=" + (page + 1)}>Seguinte</Link> : null}</div></nav> : null}
    </section>
  </div></main>;
}
