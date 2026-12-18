"use client";import{useState}from"react";import type{FormEvent}from"react";import{useRouter}from"next/navigation";import{maputoDateTimeLocalInputValue,parseMaputoLocalDateTime}from"@/lib/advertising/purchase-validation";import{createClient}from"@/lib/supabase/client";function F({error,ok}:{error:string;ok:string}){return <>{error&&<p className="partner-form-error" role="alert" aria-live="assertive">{error}</p>}{ok&&<p className="partner-form-ok" role="status" aria-live="polite">{ok}</p>}</>}export function PartnerAdRequestForm({productId,productName,productPrice,durationDays,creditPrice,creditPaymentAvailable}:{productId:string;productName:string;productPrice:number|null;durationDays:number|null;creditPrice:number|null;creditPaymentAvailable:boolean}){
 const r=useRouter();const[p,setP]=useState(false),[e,setE]=useState(""),[ok,setOk]=useState("");
 async function sub(x:FormEvent<HTMLFormElement>){
  x.preventDefault();if(p)return;setP(true);setE("");setOk("");
  const form=x.currentTarget;
  try{
   const f=new FormData(form);
   const startRaw=String(f.get("starts_at")||""),endRaw=String(f.get("ends_at")||"");
   const startIso=parseMaputoLocalDateTime(startRaw),endIso=parseMaputoLocalDateTime(endRaw);
   const start=startIso?new Date(startIso):new Date(NaN),end=endIso?new Date(endIso):new Date(NaN);
   if(!startRaw||!endRaw||!startIso||!endIso||Number.isNaN(start.getTime())||Number.isNaN(end.getTime())||start.getTime()<Date.now()||end<=start){
    setE("Indique um período válido no fuso de Moçambique, com início futuro e fim posterior ao início.");return;
   }
   if(durationDays&&((end.getTime()-start.getTime())/86400000)>durationDays){
    setE("Este formato permite no máximo "+durationDays+" dias.");return;
   }
   const targetLines=String(f.get("targets")||"").split("\n").map(v=>v.trim()).filter(Boolean);
   if(targetLines.length>20){setE("Indique no máximo 20 critérios de audiência.");return;}
   const ts=targetLines.map(v=>{const[t,...z]=v.split(":");return{type:t.trim().toUpperCase(),value:z.join(":").trim()}});
   const allowedTargetTypes=["SECTOR","PROVINCE","CITY","COMPANY_SIZE","INTENT","CATEGORY"];
   if(ts.some(v=>!allowedTargetTypes.includes(v.type)||!v.value||v.value.length>160)){
    setE("Cada critério deve usar um tipo válido (SECTOR, PROVINCE, CITY, COMPANY_SIZE, INTENT ou CATEGORY) e um valor até 160 caracteres.");
    return;
   }
   const{error}=await createClient().rpc("partner_ad_request",{p_product_id:productId,p_title:String(f.get("title")||""),p_objective:String(f.get("objective")||""),p_starts_at:startIso,p_ends_at:endIso,p_targets:ts,p_payment_method:String(f.get("payment_method")||"MPESA")});
   if(error){
    const messages:Record<string,string>={FORBIDDEN:"O seu papel não permite solicitar campanhas.",INVALID_CAMPAIGN_DATES:"O período indicado não é válido.",CAMPAIGN_EXCEEDS_PRODUCT_DURATION:"O período excede a duração deste formato.",AD_SPACE_UNAVAILABLE:"Este espaço já tem uma campanha sobreposta. Escolha outro período.",PARTNER_ACCOUNT_REQUIRED:"Não foi possível identificar a conta Parceiro.",PARTNER_CREDIT_WALLET_NOT_LINKED:"A conta Parceiro ainda não está associada a uma empresa com carteira de créditos.",PARTNER_AD_CREDIT_PRICE_NOT_CONFIGURED:"Este formato ainda não tem preço em créditos configurado.",PARTNER_CREDIT_WALLET_NOT_FOUND:"Não foi encontrada uma carteira empresarial associada.",INSUFFICIENT_CREDITS:"O saldo de créditos disponível é insuficiente.",INVALID_PAYMENT_METHOD:"Seleccione M-Pesa ou créditos."};
    setE(messages[error.message]||"Não foi possível enviar o pedido. Verifique os dados, confirme se o formato ainda está disponível ou contacte o suporte.");
   }else{setOk("Pedido enviado para análise. A activação depende de confirmação da equipa MozEmpresas.");form.reset();r.refresh();}
  }catch{
   setE("Não foi possível contactar o servidor. Verifique a ligação e tente novamente.");
  }finally{setP(false);}
 }
 return <form className="partner-form-card" onSubmit={sub} aria-label="Pedido de campanha publicitária" aria-busy={p}>
  <div className="partner-form-head"><div><span className="dashboard-kicker">Pedido de campanha</span><h3>{productName}</h3><p>{productPrice!=null?Number(productPrice).toLocaleString("pt-MZ")+" MZN":"Preço sob proposta"}{durationDays?" · até "+durationDays+" dias":""}</p></div></div>
  <label>Forma de pagamento<select name="payment_method" defaultValue="MPESA"><option value="MPESA">M-Pesa · {productPrice!=null?Number(productPrice).toLocaleString("pt-MZ")+" MZN":"preço sob proposta"}</option>{creditPaymentAvailable&&creditPrice!=null?<option value="CREDITS">{creditPrice.toLocaleString("pt-MZ")} créditos · débito após aprovação</option>:null}</select>{!creditPaymentAvailable?<small>Pagamento por créditos indisponível nesta conta/formato; pode continuar por M-Pesa.</small>:null}</label>
  <label>Nome da campanha<input name="title" required maxLength={160} placeholder="Ex.: Campanha institucional Q4"/></label>
  <label>Objectivo<textarea name="objective" required rows={3} placeholder="O que pretende alcançar?"/></label>
  <div className="partner-form-two"><label>Início<input name="starts_at" type="datetime-local" required min={maputoDateTimeLocalInputValue()}/></label><label>Fim<input name="ends_at" type="datetime-local" required/></label></div>
  <label>Alvos opcionais<small>Uma linha por alvo: PROVINCE:Maputo ou CATEGORY:Tecnologia</small><textarea name="targets" rows={3}/></label>
  <F error={e} ok={ok}/><button className="btn primary" disabled={p}>{p?"A enviar…":"Enviar pedido para análise →"}</button>
 </form>;
}
export function PartnerServiceRequestForm({serviceId,serviceName}:{serviceId:string;serviceName:string}){const r=useRouter();const[p,setP]=useState(false),[e,setE]=useState(""),[ok,setOk]=useState("");async function sub(x:FormEvent<HTMLFormElement>){x.preventDefault();setP(true);setE("");setOk("");const f=new FormData(x.currentTarget);const s=createClient();const{data:{user}}=await s.auth.getUser();if(!user){setE("Sessão expirada.");setP(false);return}const{error}=await s.from("service_requests").insert({service_id:serviceId,requester_user_id:user.id,notes:String(f.get("notes")||"")});if(error)setE(error.message);else{setOk("Pedido enviado. A equipa MozEmpresas fará o seguimento.");x.currentTarget.reset();r.refresh()}setP(false)}return <form className="partner-inline-request" onSubmit={sub}><strong>Solicitar {serviceName}</strong><textarea name="notes" rows={3} required placeholder="Necessidade, prazo ou contexto."/><F error={e} ok={ok}/><button className="btn primary" disabled={p}>{p?"A enviar…":"Solicitar serviço →"}</button></form>}export function PartnerManagerForm(){const r=useRouter();const[p,setP]=useState(false),[e,setE]=useState(""),[ok,setOk]=useState("");async function sub(x:FormEvent<HTMLFormElement>){x.preventDefault();setP(true);setE("");setOk("");const f=new FormData(x.currentTarget);const{error}=await createClient().rpc("partner_account_add_manager",{p_email:String(f.get("email")||""),p_role:String(f.get("role")||"manager")});if(error)setE(error.message);else{setOk("Gestor associado à conta.");x.currentTarget.reset();r.refresh()}setP(false)}return <form className="partner-manager-form" onSubmit={sub}><div><strong>Adicionar gestor autorizado</strong><span>O utilizador já precisa de uma conta de parceiro activa.</span></div><input name="email" type="email" required placeholder="email@empresa.co.mz"/><select name="role" defaultValue="manager"><option value="manager">Gestor</option><option value="analyst">Analista</option><option value="viewer">Visualizador</option></select><button className="btn" disabled={p}>{p?"A associar…":"Adicionar"}</button><F error={e} ok={ok}/></form>}export function PartnerSaveButton({type,id,saved=false}:{type:"opportunity"|"business";id:string;saved?:boolean}){const r=useRouter();const[p,setP]=useState(false),[done,setDone]=useState(saved);async function save(){if(done||p)return;setP(true);const s=createClient();const{data:{user}}=await s.auth.getUser();if(user){await s.from("recommendation_events").insert({user_id:user.id,business_id:type==="business"?id:null,event_type:"SAVE",metadata:type==="opportunity"?{opportunity_id:id}:{source:"partner_network"}});setDone(true);r.refresh()}setP(false)}return <button type="button" className={"btn partner-save"+(done?" saved":"")} onClick={save} disabled={p||done}>{done?"Guardado":"Guardar"}</button>}