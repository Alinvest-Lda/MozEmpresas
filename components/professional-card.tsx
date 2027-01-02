import Link from "next/link";
import type { PublicProfessional } from "@/lib/network/public-professionals";
import styles from "@/components/professionals.module.css";

export function ProfessionalCard({ person }: { person: PublicProfessional }) {
  return <Link href={"/profissionais/" + person.user_id} className={styles.card}>
    <span className={styles.avatar} aria-hidden="true">{person.full_name.trim().slice(0, 1).toUpperCase()}</span>
    <span className={styles.body}>
      <strong>{person.full_name}</strong>
      {person.headline ? <span>{person.headline}</span> : null}
      <small>{[person.business_name, person.location].filter(Boolean).join(" · ") || "Moçambique"}</small>
      {person.skills.length ? <span className={styles.skills}>{person.skills.slice(0, 4).map((skill) => <em key={skill}>{skill}</em>)}</span> : null}
    </span>
  </Link>;
}
