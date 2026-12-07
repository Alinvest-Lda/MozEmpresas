"use server";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { requireNormalAccount } from "@/lib/auth/access";
import { canManageBusiness } from "@/lib/businesses/permissions";
const httpUrl = z.string().trim().url().refine((value) => {
  const protocol = value.slice(0, value.indexOf(":")).toLowerCase();
  return protocol === "http" || protocol === "https";
});
const schema = z.object({ name:z.string().trim().min(2).max(160), description:z.string().trim().max(5000).optional(), categoryId:z.string().uuid().optional().or(z.literal("")), location:z.string().trim().max(160).optional(), phone:z.string().trim().max(40).optional(), email:z.string().trim().email().optional().or(z.literal("")), website:httpUrl.optional().or(z.literal("")), logoUrl:httpUrl.optional().or(z.literal("")), coverUrl:httpUrl.optional().or(z.literal("")), isPublic:z.enum(["true","false"]).default("true") });
function slugify(value:string){return value.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g,"").replace(/[^a-z0-9]+/g,"-").replace(/^-|-$/g,"").slice(0,80)}
export type BusinessState={error?:string};
export async function createBusiness(_state:BusinessState,formData:FormData):Promise<BusinessState>{
 const parsed=schema.safeParse({name:formData.get("name"),description:formData.get("description")||undefined,categoryId:formData.get("categoryId")||"",location:formData.get("location")||undefined,phone:formData.get("phone")||undefined,email:formData.get("email")||"",website:formData.get("website")||"",logoUrl:formData.get("logoUrl")||"",coverUrl:formData.get("coverUrl")||"",isPublic:formData.get("isPublic")||"true"});
 if(!parsed.success)return{error:"Verifique os dados introduzidos."};
 const context=await requireNormalAccount(); const supabase=context.supabase; const user=context.user; if(!user)redirect("/login");
 const base=slugify(parsed.data.name)||"empresa";
 const fingerprintInput=JSON.stringify([user.id,parsed.data.name,parsed.data.description||null,parsed.data.categoryId||null,parsed.data.location||null,parsed.data.phone||null,parsed.data.email||null,parsed.data.website||null,parsed.data.logoUrl||null,parsed.data.coverUrl||null,parsed.data.isPublic]);
 const digest=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(fingerprintInput));
 const fingerprint=Array.from(new Uint8Array(digest),(byte)=>byte.toString(16).padStart(2,"0")).join("").slice(0,12);
 // Stable owner-scoped fingerprint makes retries idempotent across sessions and
 // prevents a delayed retry from creating a second company after the one-minute window.
 const slug=base+"-"+fingerprint;
 const {data:business,error}=await supabase.from("businesses").insert({owner_id:user.id,name:parsed.data.name,slug,description:parsed.data.description||null,category_id:parsed.data.categoryId||null,location:parsed.data.location||null,phone:parsed.data.phone||null,email:parsed.data.email||null,website:parsed.data.website||null,logo_url:parsed.data.logoUrl||null,cover_url:parsed.data.coverUrl||null,is_public:parsed.data.isPublic==="true"}).select("id").single();
 if(error||!business){
  if(error?.code==="23505"){
   const {data:existing}=await supabase.from("businesses").select("id").eq("owner_id",user.id).eq("slug",slug).maybeSingle();
   if(existing){
    const {error:recoveryError}=await supabase.from("business_members").upsert({business_id:existing.id,user_id:user.id,role:"owner"},{onConflict:"business_id,user_id"});
    if(recoveryError)return{error:"A empresa já existe, mas não foi possível confirmar a associação do proprietário."};
    revalidatePath("/empresas"); revalidatePath("/dashboard"); redirect("/dashboard/empresas");
   }
  }
  return{error:"Não foi possível criar a empresa."};
 }
 const {error:memberError}=await supabase.from("business_members").insert({business_id:business.id,user_id:user.id,role:"owner"});
 if(memberError)return{error:"A empresa foi criada, mas não foi possível concluir a associação do proprietário."};
 revalidatePath("/empresas"); revalidatePath("/dashboard"); redirect("/dashboard/empresas");
}
export async function updateBusiness(_state:BusinessState,formData:FormData):Promise<BusinessState>{
 const id=String(formData.get("businessId")||"");
 const parsed=schema.safeParse({name:formData.get("name"),description:formData.get("description")||undefined,categoryId:formData.get("categoryId")||"",location:formData.get("location")||undefined,phone:formData.get("phone")||undefined,email:formData.get("email")||"",website:formData.get("website")||"",logoUrl:formData.get("logoUrl")||"",coverUrl:formData.get("coverUrl")||"",isPublic:formData.get("isPublic")||"true"});
 if(!id || !parsed.success)return{error:"Verifique os dados introduzidos."};
 const context=await requireNormalAccount(); const supabase=context.supabase; const user=context.user; if(!user)redirect("/login");
 const {data:business,error:loadError}=await supabase.from("businesses").select("id,slug,owner_id,archived_at").eq("id",id).maybeSingle();
 if(loadError || !business)return{error:"Empresa não encontrada ou sem permissão para alterar."};
 if(business.archived_at)return{error:"Esta empresa está arquivada."};
 const canManage = await canManageBusiness(supabase, user.id, id);
 if(!canManage)return{error:"Não tem permissão para alterar esta empresa."};
 const portfolioInput=Array.from({length:5},(_,index)=>({url:String(formData.get("portfolioImage"+index)||"").trim(),title:String(formData.get("portfolioTitle"+index)||"").trim()})).filter((item)=>item.url);
 if(portfolioInput.some((item)=>!httpUrl.safeParse(item.url).success || item.title.length>120))return{error:"Verifique os endereços e títulos das imagens do portfólio."};
 const seenPortfolioUrls=new Set<string>();
 const portfolio=portfolioInput.filter((item)=>{const key=new URL(item.url).toString();if(seenPortfolioUrls.has(key))return false;seenPortfolioUrls.add(key);return true;});
 const {data:previousMedia,error:mediaLoadError}=await supabase.from("business_portfolio_media").select("id").eq("business_id",id);
 if(mediaLoadError)return{error:"Não foi possível carregar o portfólio actual."};
 const {error}=await supabase.from("businesses").update({name:parsed.data.name,description:parsed.data.description||null,category_id:parsed.data.categoryId||null,location:parsed.data.location||null,phone:parsed.data.phone||null,email:parsed.data.email||null,website:parsed.data.website||null,logo_url:parsed.data.logoUrl||null,cover_url:parsed.data.coverUrl||null,is_public:parsed.data.isPublic==="true",updated_at:new Date().toISOString()}).eq("id",id);
 if(error)return{error:"Não foi possível guardar as alterações."};
 let insertedMediaIds:string[]=[];
 if(portfolio.length){
  const {data:newMedia,error:portfolioInsertError}=await supabase.from("business_portfolio_media").insert(portfolio.map((item,index)=>({business_id:id,image_url:item.url,title:item.title||null,sort_order:index}))).select("id");
  if(portfolioInsertError||!newMedia)return{error:"Os dados da empresa foram guardados, mas não foi possível guardar o novo portfólio."};
  insertedMediaIds=newMedia.map((item)=>item.id);
 }
 const previousMediaIds=(previousMedia??[]).map((item)=>item.id);
 if(previousMediaIds.length){
  const {error:portfolioDeleteError}=await supabase.from("business_portfolio_media").delete().in("id",previousMediaIds).eq("business_id",id);
  if(portfolioDeleteError){
   if(insertedMediaIds.length)await supabase.from("business_portfolio_media").delete().in("id",insertedMediaIds).eq("business_id",id);
   return{error:"Os dados da empresa foram guardados, mas não foi possível substituir o portfólio."};
  }
 }
 revalidatePath("/dashboard/empresas"); revalidatePath("/dashboard/empresas/"+id); revalidatePath("/empresas/"+business.slug); redirect("/dashboard/empresas");
}
export async function deleteBusinessAction(formData:FormData):Promise<void>{ await deleteBusiness({},formData); }
export async function deleteBusiness(_state:BusinessState,formData:FormData):Promise<BusinessState>{
 const id=String(formData.get("businessId")||""); if(!id)return{error:"Empresa inválida."};
 const context=await requireNormalAccount(); const supabase=context.supabase; const user=context.user; if(!user)redirect("/login");
 const {data:business,error:loadError}=await supabase.from("businesses").select("id,slug,owner_id,archived_at").eq("id",id).maybeSingle();
 if(loadError || !business)return{error:"Empresa não encontrada."};
 if(business.owner_id!==user.id)return{error:"Apenas o proprietário pode arquivar esta empresa."};
 if(business.archived_at)return{error:"Esta empresa já está arquivada."};
 const {error}=await supabase.from("businesses").update({archived_at:new Date().toISOString(),is_public:false,updated_at:new Date().toISOString()}).eq("id",id).eq("owner_id",user.id);
 if(error)return{error:"Não foi possível arquivar a empresa."};
 revalidatePath("/empresas"); revalidatePath("/dashboard/empresas"); revalidatePath("/dashboard/empresas/"+id); redirect("/dashboard/empresas");
}
