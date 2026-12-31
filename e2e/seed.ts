import postgres from "postgres";
import { PASSWORD, people } from "./people";

/** People, catalogue rows and one selling company; every journey creates the rest through the screens. */
export default async function seed() {
  const api = process.env.NEXT_PUBLIC_SUPABASE_URL, service = process.env.SUPABASE_SERVICE_ROLE_KEY, database = process.env.DATABASE_URL;
  if (!api || !service || !database) throw new Error("Run e2e/stack.sh start first.");
  for (const url of [api, database]) if (new URL(url).hostname !== "127.0.0.1") throw new Error("Browser tests only run against the local stack.");

  const sql = postgres(database, { max: 1, ssl: false, onnotice: () => {} });
  try {
    if ((await sql`select 1 from auth.users where email=${people.seller.email}`).length) {
      throw new Error("The stack was already used. Run e2e/stack.sh start for a clean one.");
    }
    const ids: Record<string, string> = {};
    for (const [key, person] of Object.entries(people)) {
      const response = await fetch(`${api}/auth/v1/admin/users`, {
        method: "POST",
        headers: { "content-type": "application/json", apikey: service, authorization: `Bearer ${service}` },
        body: JSON.stringify({ email: person.email, password: PASSWORD, email_confirm: true, user_metadata: { full_name: person.name } }),
      });
      if (!response.ok) throw new Error(`Could not create ${person.email}: ${response.status} ${await response.text()}`);
      ids[key] = (await response.json()).id;
      await sql`insert into public.profiles(id,full_name) values(${ids[key]},${person.name}) on conflict(id) do update set full_name=excluded.full_name`;
      if ("role" in person) await sql`insert into public.platform_members(user_id,role,active) values(${ids[key]},${person.role},true)`;
    }
    await sql`insert into public.business_categories(name,slug) values('Construção de ensaio','construcao-ensaio')`;
    await sql`insert into public.credit_packages(code,name,credit_volume,price_mzn) values('E2E','Pacote de ensaio',100,1000)`;
    const [service_] = await sql`insert into public.platform_services(slug,name,description,category,price,default_term_days)
      values('verificacao-ensaio','Verificação de ensaio','Verificação documental da empresa.','Confiança',500,30) returning id`;
    await sql`update public.business_trust_settings set service_id=${service_.id},checklist=${["Alvará"]} where kind='VERIFIED'`;
    for (const [owner, name, slug] of [["seller", "Vendas Ensaio, Lda.", "vendas-ensaio"], ["applicant", "Candidata Ensaio, Lda.", "candidata-ensaio"]]) {
      const [business] = await sql`insert into public.businesses(owner_id,name,slug,is_public,location) values(${ids[owner]},${name},${slug},true,'Maputo') returning id`;
      await sql`insert into public.business_members(business_id,user_id,role) values(${business.id},${ids[owner]},'owner') on conflict do nothing`;
      await sql`insert into public.business_credit_wallets(business_id,balance_credits) values(${business.id},5000) on conflict(business_id) do update set balance_credits=5000`;
    }
  } finally {
    await sql.end();
  }
}
