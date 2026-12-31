"use server";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { getSuperAdminContext } from "@/lib/auth/super-admin";
import { getPlatformPermissionContext } from "@/lib/auth/platform-permissions";
const uuid=z.string().uuid(), reason=z.string().trim().min(8).max(500);
async function run(rpc:string,args:Record<string,unknown>,result:string){
 const {supabase,authorized,user}=await getPlatformPermissionContext("businesses.manage");
 if(!authorized||!user)redirect("/login?next=/dashboard/admin/empresas");
 const {error}=await supabase.rpc(rpc,args);
 if(error){const m=error.message;const code=m.includes("FORBIDDEN")?"forbidden":m.includes("BUSINESS_NOT_FOUND")?"not-found":m.includes("NEW_OWNER_NOT_ACTIVE")?"owner-inactive":m.includes("BUSINESS_ALREADY_ARCHIVED")?"already-archived":m.includes("BUSINESS_NOT_ARCHIVED")?"not-archived":m.includes("BUSINESS_ARCHIVED")?"archived":m.includes("UNCHANGED")?"unchanged":"operation-failed";redirect("/dashboard/admin/empresas?result="+code);}
 revalidatePath("/dashboard/admin/empresas");revalidatePath("/empresas");revalidatePath("/dashboard/empresas");
 redirect("/dashboard/admin/empresas?result="+result);
}
export async function transferBusinessOwnership(fd:FormData){
 const b=String(fd.get("businessId")||""),email=String(fd.get("newOwnerEmail")||"").trim().toLowerCase(),r=String(fd.get("reason")||"");
 if(!uuid.safeParse(b).success||!z.string().email().max(254).safeParse(email).success||!reason.safeParse(r).success)redirect("/dashboard/admin/empresas?result=invalid");
 const {supabase,authorized,user}=await getSuperAdminContext();
 if(!authorized||!user)redirect("/login?next=/dashboard/admin/empresas");
 const {data:matches,error}=await supabase.rpc("admin_list_platform_users",{
  p_search:email,p_user_type:null,p_status:"ACTIVE",p_access:null,p_association:null,p_limit:100,p_offset:0
 });
 if(error)redirect("/dashboard/admin/empresas?result=operation-failed");
 const exact=(matches??[]).filter((candidate:any)=>String(candidate.email??"").trim().toLowerCase()===email);
 if(exact.length===0)redirect("/dashboard/admin/empresas?result=owner-email-not-found");
 if(exact.length>1)redirect("/dashboard/admin/empresas?result=owner-email-ambiguous");
 await run("admin_transfer_business_ownership",{p_business_id:b,p_new_owner_id:exact[0].id,p_reason:r},"ownership-transferred");
}
export async function setBusinessVisibility(fd:FormData){const b=String(fd.get("businessId")||""),v=String(fd.get("isPublic")||""),r=String(fd.get("reason")||"");if(!uuid.safeParse(b).success||!["true","false"].includes(v)||!reason.safeParse(r).success)redirect("/dashboard/admin/empresas?result=invalid");await run("admin_set_business_visibility",{p_business_id:b,p_is_public:v==="true",p_reason:r},"visibility-updated");}
export async function archiveBusiness(fd:FormData){const b=String(fd.get("businessId")||""),r=String(fd.get("reason")||"");if(!uuid.safeParse(b).success||!reason.safeParse(r).success)redirect("/dashboard/admin/empresas?result=invalid");await run("admin_archive_business",{p_business_id:b,p_reason:r},"archived");}
export async function restoreBusiness(fd:FormData){const b=String(fd.get("businessId")||""),r=String(fd.get("reason")||"");if(!uuid.safeParse(b).success||!reason.safeParse(r).success)redirect("/dashboard/admin/empresas?result=invalid");await run("admin_restore_business",{p_business_id:b,p_reason:r},"restored");}

export async function setBusinessSpecialTag(fd:FormData){
 const b=String(fd.get("businessId")||"");
 const tag=String(fd.get("tagKey")||"");
 const status=String(fd.get("status")||"");
 const r=String(fd.get("reason")||"");
 if(!uuid.safeParse(b).success||!["partner","sponsor","owner","verified","certified"].includes(tag)||!["active","suspended","revoked"].includes(status)||!reason.safeParse(r).success) redirect("/dashboard/admin/empresas?result=invalid");
 const {supabase,authorized,user}=await getSuperAdminContext();
 if(!authorized||!user) redirect("/login?next=/dashboard/admin/empresas");
 const {error}=await supabase.rpc("admin_set_business_special_tag",{p_business_id:b,p_tag_key:tag,p_status:status,p_reason:r});
 if(error){const code=error.message.includes("FORBIDDEN")?"forbidden":error.message.includes("BUSINESS_NOT_FOUND")?"not-found":error.message.includes("APPROVED_REQUEST_REQUIRED")?"tag-needs-request":error.message.includes("SPECIAL_TAG_NOT_ASSIGNED")?"tag-not-assigned":"operation-failed";redirect("/dashboard/admin/empresas?result="+code);}
 revalidatePath("/dashboard/admin/empresas");
 revalidatePath("/empresas","layout");
 revalidatePath("/empresas");
 revalidatePath("/dashboard/empresas");
 redirect("/dashboard/admin/empresas?result=special-tag-updated");
}
