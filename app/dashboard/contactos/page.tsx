import { redirect } from "next/navigation";

/** Former address of the company relations, now part of the network. */
export default async function LegacyBusinessContactsPage({ searchParams }: { searchParams: Promise<{ business?: string }> }) {
  const { business } = await searchParams;
  redirect("/dashboard/rede/empresa" + (business ? "?business=" + encodeURIComponent(business) : ""));
}
