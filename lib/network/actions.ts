"use server";

import { parseSkills } from "@/lib/network/skills";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { createClient } from "@/lib/supabase/server";

const profileSchema=z.object({
  headline:z.string().trim().max(160).optional(),
  about:z.string().trim().max(2000).optional(),
  skills:z.string().max(1000).optional(),
  experience:z.string().trim().max(2000).optional(),
  businessId:z.string().uuid().optional().or(z.literal("")),
  visibility:z.enum(["WEB","PUBLIC","NETWORK","PRIVATE"]),
  allowRequests:z.enum(["true","false"]),
});

async function currentUser(){
  const supabase=await createClient();
  const {data:{user}}=await supabase.auth.getUser();
  if(!user) redirect("/login");
  const {data:profile}=await supabase.from("profiles").select("account_status").eq("id",user.id).maybeSingle();
  if(profile?.account_status!=="ACTIVE") redirect("/dashboard/conta?inactive=1");
  return {supabase,user};
}

export async function saveProfessionalProfile(formData:FormData){
  const parsed=profileSchema.safeParse({
    headline:String(formData.get("headline")||""),about:String(formData.get("about")||""),
    skills:String(formData.get("skills")||""),experience:String(formData.get("experience")||""),
    businessId:String(formData.get("businessId")||""),visibility:String(formData.get("visibility")||"PUBLIC"),
    allowRequests:String(formData.get("allowRequests")||"true"),
  });
  if(!parsed.success) redirect("/dashboard/rede?error=profile");
  const {supabase,user}=await currentUser();
  const skills=parseSkills(parsed.data.skills||"");
  const {error}=await supabase.from("professional_profiles").upsert({
    user_id:user.id,headline:parsed.data.headline||null,about:parsed.data.about||null,skills,
    experience_summary:parsed.data.experience||null,business_id:parsed.data.businessId||null,
    visibility:parsed.data.visibility,allow_connection_requests:parsed.data.allowRequests==="true",updated_at:new Date().toISOString(),
  },{onConflict:"user_id"});
  if(error) redirect("/dashboard/rede?error=profile-save");
  revalidatePath("/dashboard/rede");
  revalidatePath("/profissionais","layout");
  redirect("/dashboard/rede?saved=1");
}

export async function requestProfessionalConnection(formData:FormData){
  const target=String(formData.get("recipientId")||"");
  const message=String(formData.get("message")||"").trim();
  const purpose=String(formData.get("purpose")||"COLLABORATION");
  const purposes:Record<string,string>={SUPPLIER:"Procuro fornecedor",CLIENT:"Procuro cliente",PARTNERSHIP:"Proponho parceria",SERVICE:"Ofereço serviços",COLLABORATION:"Procuro colaboração",KNOWLEDGE:"Partilha de conhecimento",OTHER:"Outro motivo"};
  if(!z.string().uuid().safeParse(target).success || !Object.hasOwn(purposes,purpose) || message.length>420) redirect("/dashboard/rede?error=request");
  const connectionMessage=`Finalidade: ${purposes[purpose]}${message?`\n${message}`:""}`;
  const {supabase}=await currentUser();
  const {error}=await supabase.rpc("request_professional_connection_f377",{p_recipient_id:target,p_message:connectionMessage});
  if(error) redirect("/dashboard/rede?error=request");
  revalidatePath("/dashboard/rede");
  redirect("/dashboard/rede?sent=1");
}

export async function respondProfessionalConnection(formData:FormData){
  const id=String(formData.get("connectionId")||"");
  const decision=String(formData.get("decision")||"");
  if(!z.string().uuid().safeParse(id).success || !["ACCEPTED","DECLINED"].includes(decision)) redirect("/dashboard/rede?error=response");
  const {supabase,user}=await currentUser();
  const {data,error}=await supabase.from("professional_connections").update({
    status:decision,updated_at:new Date().toISOString(),
  }).eq("id",id).eq("recipient_id",user.id).eq("status","PENDING").select("id").maybeSingle();
  if(error||!data) redirect("/dashboard/rede?error=response");
  revalidatePath("/dashboard/rede");
  redirect("/dashboard/rede?updated=1");
}

export async function cancelProfessionalConnection(formData:FormData){
  const id=String(formData.get("connectionId")||"");
  if(!z.string().uuid().safeParse(id).success) redirect("/dashboard/rede?error=cancel");
  const {supabase,user}=await currentUser();
  const {data,error}=await supabase.from("professional_connections").update({
    status:"CANCELLED",updated_at:new Date().toISOString(),
  }).eq("id",id).eq("requester_id",user.id).eq("status","PENDING").select("id").maybeSingle();
  if(error||!data) redirect("/dashboard/rede?error=cancel");
  revalidatePath("/dashboard/rede");
  redirect("/dashboard/rede?updated=1");
}

export async function endProfessionalConnection(formData:FormData){
  const id=String(formData.get("connectionId")||"");
  if(!z.string().uuid().safeParse(id).success) redirect("/dashboard/rede?error=end");
  const {supabase}=await currentUser();
  const {error}=await supabase.rpc("end_professional_connection",{p_connection_id:id});
  if(error) redirect("/dashboard/rede?error=end");
  revalidatePath("/dashboard/rede");
  redirect("/dashboard/rede?updated=1");
}

export async function saveProfessionalContactNote(formData:FormData){
  const contactId=String(formData.get("contactId")||"");
  const note=String(formData.get("note")||"").trim();
  if(!z.string().uuid().safeParse(contactId).success || note.length<1 || note.length>2000) redirect("/dashboard/rede?error=note");
  const {supabase,user}=await currentUser();
  const {error}=await supabase.from("professional_contact_notes").upsert({
    owner_id:user.id,contact_user_id:contactId,note,updated_at:new Date().toISOString(),
  },{onConflict:"owner_id,contact_user_id"});
  if(error) redirect("/dashboard/rede?error=note");
  revalidatePath("/dashboard/rede");
  redirect("/dashboard/rede?savedNote=1");
}
