"use server";

import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import { z } from "zod";
import { getSuperAdminContext } from "@/lib/auth/super-admin";

export async function linkPartnerBusiness(formData: FormData) {
  const accountId=String(formData.get("account_id")||"");
  const businessId=String(formData.get("business_id")||"");
  const reason=String(formData.get("reason")||"").trim();
  if(!z.string().uuid().safeParse(accountId).success || (businessId && !z.string().uuid().safeParse(businessId).success) || reason.length<8 || reason.length>500) {
    redirect("/dashboard/admin/parceiros?billing=invalid");
  }
  const {supabase,authorized}=await getSuperAdminContext();
  if(!authorized) redirect("/login?next=/dashboard/admin/parceiros");
  const {error}=await supabase.rpc("admin_link_partner_business",{
    p_account_id:accountId,
    p_business_id:businessId||null,
    p_reason:reason,
  });
  if(error) {
    const code=["BUSINESS_ALREADY_LINKED_TO_PARTNER","BUSINESS_NOT_AVAILABLE","PARTNER_ACCOUNT_NOT_FOUND"].find(x=>error.message.includes(x))||"error";
    redirect("/dashboard/admin/parceiros?billing="+code);
  }
  revalidatePath("/dashboard/admin/parceiros");
  revalidatePath("/dashboard/admin/publicidade");
  redirect("/dashboard/admin/parceiros?billing=success");
}

export async function updatePartnerAdCreditPrice(formData: FormData) {
  const productId=String(formData.get("product_id")||"");
  const raw=String(formData.get("credit_price")||"").trim();
  const creditPrice=raw===""?null:Number(raw);
  const reason=String(formData.get("reason")||"").trim();
  if(!z.string().uuid().safeParse(productId).success || (creditPrice!==null && (!Number.isInteger(creditPrice)||creditPrice<=0)) || reason.length<8 || reason.length>500) {
    redirect("/dashboard/admin/publicidade?result=credit-price-invalid");
  }
  const {supabase,authorized}=await getSuperAdminContext();
  if(!authorized) redirect("/login?next=/dashboard/admin/publicidade");
  const {error}=await supabase.rpc("admin_update_partner_ad_product_credit_price",{
    p_product_id:productId,p_credit_price:creditPrice,p_reason:reason,
  });
  if(error) redirect("/dashboard/admin/publicidade?result=credit-price-error");
  revalidatePath("/dashboard/admin/publicidade");
  revalidatePath("/parceiro/publicidade");
  redirect("/dashboard/admin/publicidade?result=credit-price-saved");
}
