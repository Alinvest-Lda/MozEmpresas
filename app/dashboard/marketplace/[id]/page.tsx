import { codeLabel } from "@/lib/ui/labels";
export const dynamic = "force-dynamic";

import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { deleteListingAttachment, updateListing, updateListingStatus } from "@/lib/commerce/actions";
import { ListingEditForm } from "@/components/listing-edit-form";
import { listingTransitions } from "@/lib/commerce/state-machine";
import { createSignedStorageUrlMap } from "@/lib/storage/signed-attachments";

export default async function ManageListingPage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ status?: string }> }) {
  const { id } = await params;
  const { status } = await searchParams;
  const attachmentMessage = status === "attachments-error"
    ? "Não foi possível concluir a operação dos anexos. Verifique o armazenamento e tente novamente."
    : status === "attachment-recovery-error"
      ? "A remoção do anexo ficou incompleta e a recuperação automática falhou. O registo foi preservado; contacte o suporte para reconciliação do ficheiro."
      : status === "attachment-deleted"
        ? "Anexo removido com sucesso."
        : "";
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const { data: ownedBusinesses } = await supabase
    .from("businesses")
    .select("id,name")
    .eq("owner_id", user.id)
    .order("name");
  const { data: memberships } = await supabase
    .from("business_members")
    .select("business_id,role")
    .eq("user_id", user.id)
    .in("role", ["owner", "admin", "operator"]);
  const memberIds = [...new Set((memberships ?? []).map((membership) => membership.business_id))];
  const { data: memberBusinesses } = memberIds.length
    ? await supabase.from("businesses").select("id,name").in("id", memberIds).order("name")
    : { data: [] as { id: string; name: string }[] };
  const businesses = [
    ...(ownedBusinesses ?? []),
    ...(memberBusinesses ?? []).filter((business) => !(ownedBusinesses ?? []).some((owned) => owned.id === business.id)),
  ];
  const businessIds = businesses.map((business) => business.id);
  if (!businessIds.length) notFound();

  const { data: listing } = await supabase
    .from("listings")
    .select("id,title,description,type,price,location,business_id,category_id,status")
    .eq("id", id)
    .maybeSingle();

  if (!listing || !listing.business_id || !businessIds.includes(listing.business_id)) notFound();

  const { data: attachments } = await supabase
    .from("listing_attachments")
    .select("id,file_name,mime_type,size_bytes,kind,storage_path,created_at")
    .eq("listing_id", id)
    .order("created_at", { ascending: true });

  const { data: moderationEvents } = await supabase
    .from("listing_moderation_events")
    .select("id,old_status,new_status,action_reason,created_at")
    .eq("listing_id", id)
    .order("created_at", { ascending: false })
    .limit(30);

  const signedUrls = await createSignedStorageUrlMap(supabase, "listing-media", (attachments ?? []).map((attachment) => attachment.storage_path));
  const attachmentRows = (attachments ?? []).flatMap((attachment) => {
    const url = signedUrls.get(attachment.storage_path);
    return url ? [{ ...attachment, url }] : [];
  });

  return (
    <main className="dashboard-main">
      <div className="dashboard-content business-registration-page">
        <header className="dashboard-topbar">
          <div className="dashboard-welcome">
            <Link href="/dashboard/marketplace" className="text-link">← Comprar e vender</Link>
            <span className="dashboard-kicker" style={{display:"block",marginTop:18}}>Gestão da oferta</span>
            <h1>{listing.title}</h1>
            <p>Actualize a informação comercial, a empresa associada e o estado de publicação desta oferta.</p>
          </div>
          <aside className="page-summary">
            <span>Estado actual</span>
            <strong>{codeLabel(listing.status)}</strong>
            <span>As alterações ficam disponíveis no marketplace de acordo com o estado escolhido.</span>
            {listing.status === "PUBLISHED" && <Link className="text-link" href={"/marketplace/" + listing.id}>Abrir oferta pública →</Link>}
          </aside>
        </header>
        {attachmentMessage && <div role="status" aria-live="polite" style={{margin:"18px 0",padding:"12px 16px",border:"1px solid #dfe3e7",borderRadius:12,background:status === "attachments-error" ? "#fff7ed" : "#f0fdf4",color:status === "attachments-error" ? "#9a3412" : "#166534"}}>{attachmentMessage}</div>}
        <div className="business-form-card">
          <div className="business-form-heading" style={{marginTop:0}}>
            <span className="dashboard-kicker">Oferta comercial</span>
            <h2>Dados da oferta</h2>
            <p>Mantenha título, descrição, preço e estado actualizados para evitar informação comercial desactualizada.</p>
          </div>
          {listing.status === "ARCHIVED"
            ? <p className="muted">Esta oferta está arquivada. O conteúdo, os anexos e o histórico foram preservados e já não podem ser alterados.</p>
            : <ListingEditForm action={updateListing} listing={listing} businesses={businesses} categories={(await supabase.from("business_categories").select("id,name").order("name").limit(100)).data ?? []} />}

          {listing.status !== "ARCHIVED" && <form action={updateListingStatus} style={{marginTop:18,padding:18,border:"1px solid #e5e7eb",borderRadius:14}}>
            <span className="dashboard-kicker">Publicação</span>
            <p className="muted">Altere rapidamente o estado desta oferta sem apagar o histórico comercial.</p>
            <input type="hidden" name="listing_id" value={listing.id} />
            <div style={{display:"flex",gap:10,flexWrap:"wrap",alignItems:"center"}}>
              <select name="status" defaultValue={listingTransitions[listing.status]?.[0] || codeLabel(listing.status)} style={{border:"1px solid #dfe3e7",borderRadius:10,padding:"10px 12px"}}>
                {(listingTransitions[listing.status] || []).map((nextStatus) => <option key={nextStatus} value={nextStatus}>{({DRAFT:"Rascunho",PUBLISHED:"Publicado",PAUSED:"Pausado",SOLD_OUT:"Esgotado",ARCHIVED:"Arquivado"} as Record<string,string>)[nextStatus] || nextStatus}</option>)}
                {!listingTransitions[listing.status]?.length && <option value={listing.status}>{({DRAFT:"Rascunho",PUBLISHED:"Publicado",PAUSED:"Pausado",SOLD_OUT:"Esgotado",ARCHIVED:"Arquivado"} as Record<string,string>)[listing.status] || codeLabel(listing.status)}</option>}
              </select>
              <button className="btn" type="submit" disabled={!listingTransitions[listing.status]?.length}>Actualizar estado</button>
            </div>
          </form>}
          <section className="business-form-card" style={{marginTop:18}}>
            <div className="business-form-heading" style={{marginTop:0}}>
              <span className="dashboard-kicker">Media</span>
              <h2>Anexos da oferta</h2>
              <p>Adicione novas imagens ou documentos no formulário e remova os ficheiros que já não devem acompanhar a oferta.</p>
            </div>
            {attachmentRows.length ? <div style={{display:"grid",gap:10}}>{attachmentRows.map((attachment) => <div key={attachment.id} style={{display:"flex",alignItems:"center",gap:12,padding:"12px 14px",border:"1px solid #e5e7eb",borderRadius:12}}>{attachment.kind === "IMAGE" ? <img src={attachment.url} alt="" style={{width:64,height:48,objectFit:"cover",borderRadius:8}} /> : <span style={{width:64,height:48,display:"grid",placeItems:"center",background:"#f3f4f6",borderRadius:8,fontSize:11,fontWeight:800}}>DOC</span>}<div style={{minWidth:0,flex:1}}><strong style={{display:"block",overflow:"hidden",textOverflow:"ellipsis",whiteSpace:"nowrap"}}>{attachment.file_name}</strong><small>{Math.ceil(attachment.size_bytes / 1024)} KB</small></div><a className="text-link" href={attachment.url} target="_blank" rel="noreferrer">Abrir</a>{listing.status !== "ARCHIVED" && <form action={deleteListingAttachment}><input type="hidden" name="attachment_id" value={attachment.id}/><button className="btn" type="submit">Remover</button></form>}</div>)}</div> : <p className="muted">Ainda não existem anexos nesta oferta.</p>}
          </section>
          <section className="business-form-card" style={{marginTop:18}}>
            <div className="business-form-heading" style={{marginTop:0}}>
              <span className="dashboard-kicker">Auditoria</span>
              <h2>Histórico de estados</h2>
              <p>Registo cronológico das alterações de publicação desta oferta.</p>
            </div>
            {(moderationEvents ?? []).length ? <ol style={{display:"grid",gap:12,paddingLeft:20,margin:0}}>{(moderationEvents ?? []).map((event) => <li key={event.id}><strong>{event.old_status ? codeLabel(event.old_status) : "Criação"} → {codeLabel(event.new_status)}</strong><div className="muted" style={{fontSize:12}}>{new Date(event.created_at).toLocaleString("pt-MZ", { timeZone: "Africa/Maputo" })}</div>{event.action_reason && <p style={{margin:"4px 0 0",fontSize:13}}>Motivo: {event.action_reason}</p>}</li>)}</ol> : <p className="muted">Ainda não existem alterações de estado registadas.</p>}
          </section>
        </div>
      </div>
    </main>
  );
}
