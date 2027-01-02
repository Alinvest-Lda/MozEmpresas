export type Suggestion = {
  user_id: string; full_name: string; location: string | null; headline: string | null; business_name: string | null; visibility: string;
  needed_skills: string[]; shared_skills: string[]; same_business: boolean; same_location: boolean;
};

/** Why a person is suggested, most useful reason first. */
export function suggestionReason(person: Suggestion) {
  if (person.needed_skills.length) return "Tem competências que procura: " + person.needed_skills.slice(0, 3).join(", ");
  if (person.shared_skills.length) return "Competências em comum: " + person.shared_skills.slice(0, 3).join(", ");
  if (person.same_business) return "Trabalha na mesma empresa";
  return person.location ? "Também em " + person.location : "Na sua zona";
}

export type PastConnection = {
  connection_id: string; full_name: string | null; requested_by_me: boolean; outcome: string;
  requested_at: string; accepted_at: string | null; closed_at: string;
};

const day = (value: string) => new Date(value).toLocaleDateString("pt-MZ", { timeZone: "Africa/Maputo" });

export function connectionHistory(item: PastConnection) {
  const asked = (item.requested_by_me ? "Pedido enviado em " : "Pedido recebido em ") + day(item.requested_at);
  if (item.outcome === "ENDED") return [asked, item.accepted_at ? "aceite em " + day(item.accepted_at) : "", "ligação terminada em " + day(item.closed_at)].filter(Boolean).join(" · ");
  return asked + " · " + (item.outcome === "DECLINED" ? "não aceite em " : "cancelado em ") + day(item.closed_at);
}
