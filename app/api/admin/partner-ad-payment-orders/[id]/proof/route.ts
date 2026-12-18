import { NextResponse } from "next/server";
import { getSuperAdminContext } from "@/lib/auth/super-admin";
import { createServiceRoleClient } from "@/lib/supabase/service-role";

const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const TTL=60;

export async function GET(_request:Request,{params}:{params:Promise<{id:string}>}) {
  const {id}=await params;
  if(!UUID.test(id)) return NextResponse.json({error:"Ordem inválida."},{status:400});
  const {supabase,authorized}=await getSuperAdminContext();
  if(!authorized) return NextResponse.json({error:"Acesso não autorizado."},{status:403});
  const {data:order,error}=await supabase.from("partner_ad_payment_orders")
    .select("proof_path").eq("id",id).maybeSingle();
  if(error) return NextResponse.json({error:"Não foi possível consultar a ordem."},{status:500});
  if(!order?.proof_path) return NextResponse.json({error:"Comprovativo não disponível."},{status:404});
  let admin;
  try { admin=createServiceRoleClient(); }
  catch { return NextResponse.json({error:"Armazenamento seguro indisponível."},{status:503}); }
  const {data,error:signError}=await admin.storage.from("partner-payment-proofs").createSignedUrl(order.proof_path,TTL,{download:true});
  if(signError||!data?.signedUrl) return NextResponse.json({error:"Não foi possível abrir o comprovativo."},{status:503});
  return NextResponse.redirect(data.signedUrl,{status:303,headers:{"Cache-Control":"private, no-store, max-age=0"}});
}
