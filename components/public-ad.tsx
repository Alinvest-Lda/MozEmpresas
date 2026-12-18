"use client";

import { useEffect, useState } from "react";
import { safeHref } from "@/lib/security/safe-href";

type Ad={campaign_source:"business"|"partner";campaign_id:string;title:string;headline:string|null;body:string|null;image_url:string|null;target_url:string|null;cta_label:string|null;alt_text:string|null;creative_type:string;score:number};
type Props={surface:"HOME"|"DIRECTORY"|"MARKETPLACE"|"OPPORTUNITIES";slot?:"HERO"|"BILLBOARD"|"EXCLUSIVE"|"FEATURED"|"INFEED"|"CONTEXT";variant?:"standard"|"billboard";className?:string;context?:Record<string,string>;interests?:string[]};

function visitorKey(){
 if(typeof window==="undefined") return "";
 try {
  const key=window.localStorage.getItem("mozempresas_ad_visitor");
  if(key && key.length>=16 && key.length<=120) return key;
  const value=typeof crypto!=="undefined" && typeof crypto.randomUUID==="function"
    ? crypto.randomUUID()
    : "visitor-"+Math.random().toString(36).slice(2).padEnd(24,"0");
  window.localStorage.setItem("mozempresas_ad_visitor",value);
  return value;
 } catch {
  // Privacy settings may block storage. Keep ads optional instead of breaking the page.
  return "";
 }
}

export function PublicAd({surface,slot="BILLBOARD",variant="standard",className="",context={},interests=[]}:Props){
 const[ad,setAd]=useState<Ad|null>(null);
 const[failedImageUrl,setFailedImageUrl]=useState<string|null>(null);
 const boundedContext=Object.fromEntries(Object.entries(context).slice(0,20).map(([key,value])=>[key.slice(0,80),String(value).slice(0,160)]));
 const boundedInterests=[...new Set(interests.map(value=>value.trim().slice(0,100)).filter(Boolean))].slice(0,20);
 useEffect(()=>{
  let active=true;
  const controller=new AbortController();
  setAd(null);
  const key=visitorKey();
  if(!key)return ()=>{active=false;controller.abort();};
  fetch("/api/ads/decision",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({visitorKey:key,surface,slot,context:boundedContext,interests:boundedInterests}),signal:controller.signal})
   .then(r=>r.ok?r.json():null)
   .then(v=>{if(active)setAd(v?.ad??null)})
   .catch(()=>{if(active)setAd(null)});
  return ()=>{active=false;controller.abort();};
 },[surface,slot,JSON.stringify(context),JSON.stringify(interests)]);
 if(!ad)return null;
 const safeImageUrl=safeHref(ad.image_url);
 const safeTargetUrl=safeHref(ad.target_url);
 const showImage=Boolean(safeImageUrl&&failedImageUrl!==safeImageUrl);
 const imageFallback=()=>setFailedImageUrl(safeImageUrl);
 const click=()=>{
  const key=visitorKey();
  if(!key)return;
  void fetch("/api/ads/event",{method:"POST",keepalive:true,headers:{"Content-Type":"application/json"},body:JSON.stringify({visitorKey:key,campaignSource:ad.campaign_source,campaignId:ad.campaign_id,surface,slot,eventType:"CLICK",context:boundedContext})}).catch(()=>{});
 };
 if(variant==="billboard") return <aside className={"public-ad public-ad-billboard "+className} aria-label={ad.campaign_source==="partner"?"Publicidade de parceiro":"Publicidade empresarial"}>
  {showImage?<img className="public-ad-billboard-image" src={safeImageUrl!} alt={ad.alt_text||ad.headline||ad.title} onError={imageFallback}/>:<div className="public-ad-billboard-image-fallback" aria-hidden="true"/>}
  <div className="public-ad-billboard-overlay"/>
  <div className="public-ad-billboard-content">
   <span className="public-ad-billboard-kicker">{ad.campaign_source==="partner"?"Parceiro em destaque":"Publicidade empresarial"}</span>
   <div className="public-ad-billboard-copy"><h2>{ad.headline||ad.title}</h2>{ad.body&&<p>{ad.body}</p>}</div>
   {safeTargetUrl&&<a href={safeTargetUrl} onClick={click} className="public-ad-billboard-cta">{ad.cta_label||"Saber mais"} <b>→</b></a>}
  </div>
 </aside>;
 return <aside className={"public-ad "+className} aria-label="Publicidade">
  <div className="public-ad-media">{showImage?<img src={safeImageUrl!} alt={ad.alt_text||ad.headline||ad.title} onError={imageFallback}/>:<span>PUBLICIDADE</span>}</div>
  <div className="public-ad-copy"><small>Publicidade</small><h3>{ad.headline||ad.title}</h3>{ad.body&&<p>{ad.body}</p>}{safeTargetUrl&&<a href={safeTargetUrl} onClick={click} className="btn primary">{ad.cta_label||"Saber mais"} →</a>}</div>
 </aside>;
}
