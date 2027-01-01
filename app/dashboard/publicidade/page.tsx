export const dynamic = "force-dynamic";

import { loadPriceSurcharge } from "@/lib/finance/surcharge";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { purchaseAdCredits, requestAdMpesaPayment } from "@/lib/advertising/actions";
import { AdvertisingPurchaseForm } from "@/components/advertising-purchase-form";
import { isValidAdSurfaceSlot } from "@/lib/advertising/placements";

const placement: Record<string, string> = { DIRECTORY:"Directório", MARKETPLACE:"Marketplace", HOME:"Página inicial", OPPORTUNITIES:"Oportunidades" };

function money(value: number | string | null | undefined) {
  return value == null ? "—" : Number(value).toLocaleString("pt-MZ") + " MZN";
}
function campaignStatusLabel(p:{status:string|null;payment_method:string|null;paid_at:string|null;credits_charged?:number|null}) {
  if(p.status==="PENDING"&&p.payment_method==="MPESA") return p.paid_at?"Pagamento confirmado · aguarda activação":"A aguardar pagamento";
  if(p.status==="PENDING"&&p.payment_method==="CREDITS"&&Number(p.credits_charged??0)>0) return "Créditos debitados · aguarda activação";
  const labels:Record<string,string>={DRAFT:"Rascunho",PENDING:"Pendente",ACTIVE:"Activa",PAUSED:"Pausada",EXPIRED:"Expirada",CANCELLED:"Cancelada"};
  return labels[p.status||""]||p.status||"—";
}

export default async function PublicidadePage({ searchParams }: { searchParams: Promise<{success?:string;error?:string;repetir?:string}> }) {
  const params = await searchParams;
  const supabase = await createClient();
  const { data:{user} } = await supabase.auth.getUser();
  if (!user) return null;

  const [{data:owned,error:ownedError},{data:members,error:membersError},{data:products,error:productsError},{data:categories,error:categoriesError},{data:campaignMetrics,error:campaignMetricsError}] = await Promise.all([
    supabase.from("businesses").select("id,name").eq("owner_id",user.id).is("archived_at",null).order("name"),
    supabase.from("business_members").select("business_id").eq("user_id",user.id).in("role",["owner","admin","operator"]),
    supabase.from("ad_products").select("id,name,placement,slot,description,duration_days,direct_price_mzn,credit_price,capacity,access_type,audience_level").eq("active",true).order("placement").order("duration_days"),
    supabase.from("business_categories").select("name").order("name"),
    supabase.rpc("business_ad_campaign_metrics"),
  ]);
  const ids=[...new Set((members??[]).map(x=>x.business_id))];
  const {data:managed,error:managedError}=ids.length ? await supabase.from("businesses").select("id,name").in("id",ids).is("archived_at",null).order("name") : {data:[] as {id:string;name:string}[],error:null};
  const businesses=[...(owned??[]),...(managed??[]).filter(b=>!(owned??[]).some(o=>o.id===b.id))];
  const businessIds=businesses.map((business)=>business.id);
  const {data:promotions,error:promotionsError}=businessIds.length
    ? await supabase.from("business_promotions").select("id,title,placement,status,starts_at,ends_at,payment_method,payment_reference,paid_at,price_mzn,credits_charged,business_id,ad_product_id,listing_id,businesses:business_id(name)").in("business_id",businessIds).order("created_at",{ascending:false}).limit(100)
    : {data:[] as {id:string;title:string|null;placement:string;status:string;starts_at:string;ends_at:string|null;payment_method:string|null;payment_reference:string|null;paid_at:string|null;price_mzn:number|null;credits_charged:number|null;business_id:string;ad_product_id:string|null;listing_id:string|null;businesses:{name:string}|{name:string}[]|null}[],error:null};
  const {data:listings,error:listingsError}=businessIds.length
    ? await supabase.from("listings").select("id,title,business_id").in("business_id",businessIds).eq("status","PUBLISHED").order("title").limit(500)
    : {data:[] as {id:string;title:string;business_id:string}[],error:null};
  const {data:wallets,error:walletsError}=businesses.length ? await supabase.from("business_credit_wallets").select("business_id,balance_credits").in("business_id",businesses.map(b=>b.id)) : {data:[] as {business_id:string;balance_credits:number}[],error:null};
  const walletMap=Object.fromEntries((wallets??[]).map(w=>[w.business_id,w.balance_credits]));
  const surcharge=await loadPriceSurcharge(supabase);
  const paidProducts=(products??[]).filter(p=>p.access_type==="PAID" && isValidAdSurfaceSlot(p.placement,p.slot) && Number.isFinite(Number(p.direct_price_mzn)) && Number(p.direct_price_mzn)>0 && Number.isInteger(Number(p.duration_days)) && Number(p.duration_days)>0 && Number.isInteger(Number(p.capacity)) && Number(p.capacity)>0 && Number.isFinite(Number(p.credit_price)) && Number(p.credit_price)>=0);
  const source=params.repetir?(promotions??[]).find(p=>p.id===params.repetir):undefined;
  const repeated=source&&paidProducts.some(p=>p.id===source.ad_product_id)?source:undefined;
  const {data:repeatedTargets}=repeated?await supabase.from("business_promotion_targets").select("target_type,target_value").eq("promotion_id",repeated.id):{data:[] as {target_type:string;target_value:string}[]};
  const targets=(type:string)=>(repeatedTargets??[]).filter(t=>t.target_type===type).map(t=>t.target_value);
  const metricsByCampaign=new Map<string,{impressions:number;clicks:number}>((campaignMetrics??[]).map((x:any)=>[x.campaign_id,{impressions:Number(x.impressions??0),clicks:Number(x.clicks??0)}] as [string,{impressions:number;clicks:number}]));
  const businessScopeIncomplete=Boolean(ownedError||membersError||managedError);
  const campaignImpressions=businessScopeIncomplete||campaignMetricsError||promotionsError?null:(promotions??[]).reduce((sum,p)=>sum+(metricsByCampaign.get(p.id)?.impressions??0),0);
  const campaignClicks=businessScopeIncomplete||campaignMetricsError||promotionsError?null:(promotions??[]).reduce((sum,p)=>sum+(metricsByCampaign.get(p.id)?.clicks??0),0);
  const campaignInvestment=businessScopeIncomplete||promotionsError?null:(promotions??[]).reduce((sum,p)=>sum+(["MPESA","DIRECT"].includes(p.payment_method??"")&&Boolean(p.paid_at)?Number(p.price_mzn??0):0),0);
  const campaignCtr=campaignImpressions!==null&&campaignClicks!==null&&campaignImpressions>0?campaignClicks/campaignImpressions*100:null;
  const loadErrors=[ownedError,membersError,managedError,productsError,categoriesError,campaignMetricsError,promotionsError,listingsError,walletsError].filter(Boolean);

  const flash=params.success==="credits"?"Campanha registada e créditos debitados.":params.success==="mpesa"?"Pedido registado. A equipa confirma o pagamento antes de activar a campanha.":params.error==="credits"?"Créditos insuficientes.":params.error==="availability"?"O espaço está ocupado nesse período.":params.error==="listing"?"A oferta escolhida não pertence a esta empresa.":params.error==="invalid"?"Reveja a empresa, o formato e a data de início.":params.error==="setup"?"Este pagamento não está disponível de momento. Use créditos ou tente mais tarde.":params.error?"Não foi possível concluir a operação.":"";

  return <main className="dashboard-main"><div className="dashboard-content">
    {flash && <div className="notice" role={params.error?"alert":"status"}>{flash}</div>}
    {loadErrors.length>0&&<div className="notice" role="alert">Não foi possível carregar integralmente os dados de publicidade. As listas ou indicadores afectados são apresentados como indisponíveis; um resultado vazio não confirma ausência de registos.</div>}
    <header className="dashboard-topbar">
      <div><span className="dashboard-kicker">Presença · Publicidade</span><h1>Publicidade</h1><p>Visibilidade adicional nos espaços publicitários limitados do MozEmpresas. A presença normal no Directório e no Marketplace continua gratuita.</p></div>
    </header>

    <section className="dashboard-section" style={{marginTop:18}}>
      <div className="dashboard-section-head"><div><span className="dashboard-kicker">Como funciona</span><h2>A presença é gratuita, a publicidade é opcional</h2><p className="muted">A presença normal é a base gratuita do ecossistema. Publicidade é uma compra opcional para obter exposição adicional.</p></div></div>
      <div className="grid" style={{gridTemplateColumns:"repeat(auto-fit,minmax(min(100%,240px),1fr))"}}>
        <div className="card"><span className="dashboard-kicker">Gratuito</span><h3>Presença orgânica</h3><p className="muted">Empresa no Directório e produtos/serviços no Marketplace.</p></div>
        <div className="card"><span className="dashboard-kicker">Opcional</span><h3>Publicidade</h3><p className="muted">Espaços limitados para dar maior destaque a uma empresa, oferta ou campanha.</p></div>
      </div>
    </section>

    <section className="dashboard-section" id="contratar" style={{marginTop:18}}>
      {params.repetir?<p className="notice" role="status">{repeated?`A repetir "${repeated.title}". Escolha a nova data de início e confirme os preços de hoje.`:"O formato desta campanha já não está à venda. Escolha outro abaixo."}</p>:null}
      <div className="dashboard-section-head"><div><span className="dashboard-kicker">Nova campanha</span><h2>Contratar publicidade</h2><p className="muted">Indique o espaço, a duração e a audiência. O valor final é calculado à medida que escolhe.</p></div></div>
      {productsError||categoriesError||ownedError||membersError||managedError||walletsError ? <div className="notice" role="alert">O formulário não pode ser apresentado com segurança porque falhou o carregamento do catálogo, das empresas, das categorias ou das carteiras. Actualize a página ou tente mais tarde.</div> : <AdvertisingPurchaseForm surcharge={surcharge} key={repeated?.id??"nova"} initial={repeated?{businessId:repeated.business_id,productId:repeated.ad_product_id!,listingId:repeated.listing_id??"",title:repeated.title??"",locations:targets("LOCATION"),categories:targets("CATEGORY")}:undefined} businesses={businesses} listings={listings??[]} products={paidProducts} categories={categories??[]} wallets={walletMap} creditAction={purchaseAdCredits} mpesaAction={requestAdMpesaPayment}/>}
    </section>

    <section className="dashboard-section" style={{marginTop:18}}>
      <div className="dashboard-section-head"><div><span className="dashboard-kicker">Desempenho e investimento</span><h2>Análise das campanhas</h2><p className="muted">Indicadores agregados das campanhas visíveis no histórico (até 100 registos recentes).</p></div></div>
      <div className="metric-cards">
        <div><span>Investimento registado</span><strong>{campaignInvestment===null?"—":money(campaignInvestment)}</strong><small>Soma apenas pagamentos M-Pesa/directos com liquidação confirmada; compras por créditos não são convertidas para MZN.</small></div>
        <div><span>Impressões</span><strong>{campaignImpressions===null?"—":campaignImpressions.toLocaleString("pt-MZ")}</strong><small>Exibições registadas</small></div>
        <div><span>Cliques</span><strong>{campaignClicks===null?"—":campaignClicks.toLocaleString("pt-MZ")}</strong><small>Interacções registadas</small></div>
        <div><span>CTR</span><strong>{campaignCtr===null?"—":campaignCtr.toLocaleString("pt-MZ",{maximumFractionDigits:2})+"%"}</strong><small>Cliques ÷ impressões</small></div>
      </div>
    </section>

    <section className="dashboard-section" style={{marginTop:18}}>
      <div className="dashboard-section-head"><div><span className="dashboard-kicker">Campanhas</span><h2>Histórico publicitário</h2><p className="muted">Aqui ficam apenas campanhas publicitárias. Os Serviços MozEmpresas têm espaço próprio.</p></div><Link href="/dashboard/servicos" className="text-link">Ver Serviços MozEmpresas →</Link></div>
      {businessScopeIncomplete||promotionsError ? <div className="notice" role="alert">O histórico não está disponível integralmente porque falhou uma consulta de empresas ou campanhas.</div> : (promotions??[]).length ? (promotions??[]).map(p=>{const b=Array.isArray(p.businesses)?p.businesses[0]:p.businesses;const m=metricsByCampaign.get(p.id);return <div key={p.id} style={{display:"flex",justifyContent:"space-between",gap:16,padding:"14px 0",borderTop:"1px solid #eee"}}><div><strong>{p.title}</strong><div className="muted">{b?.name||"Empresa"} · {placement[p.placement]||p.placement} · {p.payment_method==="CREDITS"?String(p.credits_charged??0)+" créditos":money(p.price_mzn)}{p.payment_method==="MPESA"?(p.paid_at?" · M-Pesa confirmado · "+(p.payment_reference||"referência registada"):" · A aguardar confirmação M-Pesa"):""}</div><div className="muted">{campaignMetricsError?"Métricas indisponíveis":`${(m?.impressions??0).toLocaleString("pt-MZ")} impressões · ${(m?.clicks??0).toLocaleString("pt-MZ")} cliques · CTR ${(m?.impressions??0)>0?((m?.clicks??0)/(m?.impressions??1)*100).toLocaleString("pt-MZ",{maximumFractionDigits:2})+"%":"—"}`}</div></div><span><span className="status-pill">{campaignStatusLabel(p)}</span>{["ACTIVE","EXPIRED","PAUSED"].includes(p.status)?<> <Link className="text-link" href={`/dashboard/publicidade?repetir=${p.id}#contratar`} aria-label={`Repetir a campanha ${p.title??""}`}>Repetir</Link></>:null}</span></div>}) : <p className="muted">Ainda não existem campanhas publicitárias.</p>}
    </section>
  </div></main>;
}
