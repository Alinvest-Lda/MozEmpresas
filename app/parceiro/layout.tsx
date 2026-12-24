import { redirect } from "next/navigation";

export default function PartnerLayout() {
  redirect("/?partner_portal=retired");
}
