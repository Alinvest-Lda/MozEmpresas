"use server";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { requireNormalAccount } from "@/lib/auth/access";
import { canManageBusiness } from "@/lib/businesses/permissions";
import { isSafeHref } from "@/lib/security/safe-href";
const schema = z.object({ name:z.string().trim().min(2).max(160), description:z.string().trim().max(5000).optional(), categoryId:z.string().uuid().optional().or(z.literal("")), location:z.string().trim().max(160).optional(), phone:z.string().trim().max(40).optional(), email:z.string().trim().email().optional().or(z.literal("")), website:z.string().trim().refine(value => !value || isSafeHref(value), "URL inválido.").optional().or(z.literal("")), logoUrl:z.string().trim().refine(value => !value || isSafeHref(value), "URL inválido.").optional().or(z.literal("")), coverUrl:z.string().trim().refine(value => !value || isSafeHref(value), "URL inválido.").optional().or(z.literal("")), isPublic:z.enum(["true","false"]).default("true") });
function slugify(value:string){return value.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g,"").replace(/[^a-z0-9]+/g,"-").replace(/^-|-$/g,"").slice(0,80)}
export type BusinessState={error?:string};
export async function createBusiness(_state:BusinessState,formData:FormData):Promise<BusinessState>{
 const parsed=schema.safeParse({name:formData.get("name"),description:formData.get("description")||undefined,categoryId:formData.get("categoryId")||"",location:formData.get("location")||undefined,phone:formData.get("phone")||undefined,email:formData.get("email")||"",website:formData.get("website")||"",logoUrl:formData.get("logoUrl")||"",coverUrl:formData.get("coverUrl")||"",isPublic:formData.get("isPublic")||"true"});
 if(!parsed.success)return{error:"Verifique os dados introduzidos."};
 const context=await requireNormalAccount(); const supabase=context.supabase; const user=context.user; if(!user)redirect("/login");
 let slug=slugify(parsed.data.name); const {data:existing}=await supabase.from("businesses").select("id").eq("slug",slug).maybeSingle(); if(existing)slug=slug+"-"+crypto.randomUUID().slice(0,8);
 const {data:businessId,error}=await supabase.rpc("create_business_with_owner",{p_name:parsed.data.name,p_slug:slug,p_description:parsed.data.description||null,p_category_id:parsed.data.categoryId||null,p_location:parsed.data.location||null,p_phone:parsed.data.phone||null,p_email:parsed.data.email||null,p_website:parsed.data.website||null,p_logo_url:parsed.data.logoUrl||null,p_cover_url:parsed.data.coverUrl||null,p_is_public:parsed.data.isPublic==="true"});
 if(error||!businessId)return{error:"Não foi possível criar a empresa e associar o proprietário. Verifique se o endereço já está em uso e tente novamente."};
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
 const portfolio=Array.from({length:5},(_,index)=>({url:String(formData.get("portfolioImage"+index)||"").trim(),title:String(formData.get("portfolioTitle"+index)||"").trim()})).filter((item)=>item.url);
 if(portfolio.some((item)=>!isSafeHref(item.url)))return{error:"Verifique os endereços das imagens do portfólio."};
 const {error}=await supabase.rpc("update_business_with_portfolio",{p_business_id:id,p_name:parsed.data.name,p_description:parsed.data.description||null,p_category_id:parsed.data.categoryId||null,p_location:parsed.data.location||null,p_phone:parsed.data.phone||null,p_email:parsed.data.email||null,p_website:parsed.data.website||null,p_logo_url:parsed.data.logoUrl||null,p_cover_url:parsed.data.coverUrl||null,p_is_public:parsed.data.isPublic==="true",p_portfolio:portfolio.map((item)=>({url:item.url,title:item.title||null}))});
 if(error)return{error:"Não foi possível guardar as alterações da empresa e do portfólio. Nenhuma alteração parcial foi aplicada."};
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
