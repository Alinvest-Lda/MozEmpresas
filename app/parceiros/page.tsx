import Link from "next/link";

const roles = [
  { number:"01", title:"Propor", text:"Apresente iniciativas de interesse para a comunidade. A equipa MozEmpresas avalia, prepara e acompanha a publicação de oportunidades institucionais." },
  { number:"02", title:"Posicionar", text:"Dê mais visibilidade à sua organização, marca, produto, serviço ou oportunidade através de publicidade e campanhas no MozEmpresas." },
  { number:"03", title:"Obter inteligência", text:"Saiba onde está a procura, como o mercado está a mover-se e como a sua organização está posicionada, através de dados e análises." },
];

export default function ParceirosPage() {
  return (
    <main className="page partners-v2">
      <div className="container">
        <section className="partners-v2-hero">
          <div>
            <span className="eyebrow">Para organizações</span>
            <h1>Chegue ao público certo. <span>Com mais contexto.</span></h1>
            <p>O MozEmpresas acompanha a presença institucional das organizações, a divulgação de oportunidades, a exposição perante o público empresarial e o acesso a informação para apoiar decisões.</p>
            <div className="cta-actions"><Link href="/contactos" className="btn primary">Falar com o MozEmpresas →</Link><Link href="/oportunidades" className="btn">Ver oportunidades</Link></div>
          </div>
          <aside className="partners-v2-side">
            <span className="eyebrow">Relações institucionais</span>
            <strong>Propor</strong><strong>Posicionar</strong><strong>Obter inteligência</strong>
            <small>A presença institucional, os contactos e as iniciativas são acompanhados pela equipa MozEmpresas. Não existe portal autónomo de parceiro.</small>
          </aside>
        </section>

        <section className="partners-v2-roles">
          {roles.map(item => <article key={item.number}><span>{item.number}</span><h2>{item.title}</h2><p>{item.text}</p><Link href="/contactos">Saber como funciona →</Link></article>)}
        </section>

        <section id="inteligencia" className="partners-v2-flow">
          <div className="partners-v2-flow-copy"><span className="eyebrow">Um ciclo de actividade</span><h2>Apresente uma iniciativa. A equipa acompanha a publicação, a exposição e a informação relevante.</h2><p>O valor não termina na publicação. A organização pode acordar com a equipa a promoção da sua actividade e solicitar informação adicional para apoiar decisões.</p></div>
          <div className="partners-v2-steps">
            <div><b>01</b><div><strong>Proponha</strong><span>Partilhe a iniciativa, as condições e o período de participação com a equipa MozEmpresas.</span></div></div>
            <div><b>02</b><div><strong>Posicione</strong><span>Escolha exposição, destaque ou campanha para chegar melhor ao público.</span></div></div>
            <div><b>03</b><div><strong>Obtenha inteligência</strong><span>Saiba mais sobre procura, mercado, exposição, reputação e oportunidades de decisão.</span></div></div>
          </div>
        </section>

        <section id="servicos" className="partners-v2-catalogue">
          <div className="partners-v2-section-head"><div><span className="eyebrow">O que pode fazer</span><h2>Serviços e possibilidades</h2></div></div>
          <div className="partners-v2-catalogue-grid">
            <article><span>ACTIVIDADE</span><h3>Propor oportunidades</h3><p>Apresente financiamentos, programas de apoio ao empresariado, iniciativas juvenis, formação, inovação e internacionalização para avaliação e acompanhamento pela equipa.</p><Link href="/oportunidades">Ver oportunidades públicas →</Link></article>
            <article><span>EXPOSIÇÃO</span><h3>Promover actividade</h3><p>Publicidade, destaques, patrocínios e campanhas para apresentar a sua actividade ao público do MozEmpresas.</p><Link href="/contactos">Falar sobre exposição →</Link></article>
            <article><span>INTELIGÊNCIA · DADOS</span><h3>Obter inteligência</h3><p>Dados empresariais, procura, mercado, sectores, benchmarking, verificação, reputação e estudos personalizados para apoiar decisões.</p><Link href="/contactos">Falar sobre inteligência →</Link></article>
          </div>
        </section>

        <section className="partners-v2-cta">
          <div><span className="eyebrow">Relações institucionais</span><h2>Representa uma organização?</h2><p>A presença institucional, os contactos e as iniciativas são acompanhados pela equipa MozEmpresas. Não existe portal autónomo de parceiro. Contacte-nos para avaliar oportunidades de colaboração.</p></div>
          <Link href="/contactos" className="btn primary">Contactar a equipa →</Link>
        </section>
      </div>
      <style>{`
        .partners-v2{background:var(--color-surface)}.partners-v2-hero{display:grid;grid-template-columns:minmax(0,1fr);gap:45px;padding:var(--section-space) 0 var(--section-space);align-items:center}.partners-v2-hero h1{margin:12px 0 18px}.partners-v2-hero h1 span{color:var(--color-brand)}.partners-v2-hero p{max-width:720px;font-size:var(--text-lead);line-height:1.65;color:var(--color-text-muted)}.partners-v2-side{border:1px solid var(--color-border);border-radius:16px;padding:23px;background:var(--color-surface-soft)}.partners-v2-side strong{display:block;font-size:23px;letter-spacing:-.03em;padding:12px 0;border-bottom:1px solid var(--color-border)}.partners-v2-side small{display:block;color:var(--color-text-muted);font-size:12px;line-height:1.5;margin-top:15px}.partners-v2-roles{display:grid;grid-template-columns:repeat(3,1fr);gap:10px;padding:20px 0 var(--section-space)}.partners-v2-roles article{padding:24px;border:1px solid var(--color-border);border-radius:16px}.partners-v2-roles article>span{font-size:12px;font-weight:700;color:var(--color-brand)}.partners-v2-roles h2{font-size:var(--text-section);letter-spacing:-.02em;margin:9px 0}.partners-v2-roles p{font-size:var(--font-size-sm);line-height:1.65;color:var(--color-text-muted);min-height:72px}.partners-v2-roles a,.partners-v2-catalogue a{font-size:12px;color:var(--color-brand);font-weight:700}.partners-v2-flow{display:grid;grid-template-columns:1fr 1fr;gap:45px;background:var(--color-surface-soft);border-radius:16px;padding:34px;margin-bottom:60px}.partners-v2-flow h2{font-size:var(--text-section);line-height:1.18;letter-spacing:-.02em;margin:9px 0}.partners-v2-flow p{font-size:var(--font-size-sm);line-height:1.65;color:var(--color-text-muted)}.partners-v2-steps>div{display:grid;grid-template-columns:38px 1fr;gap:12px;padding:14px 0;border-bottom:1px solid var(--color-border)}.partners-v2-steps b{color:var(--color-brand);font-size:12px}.partners-v2-steps strong,.partners-v2-steps span{display:block}.partners-v2-steps strong{font-size:12px}.partners-v2-steps span{font-size:12px;color:var(--color-text-muted);line-height:1.5;margin-top:3px}.partners-v2-section-head{margin-bottom:20px}.partners-v2-section-head h2{font-size:var(--text-section);letter-spacing:-.02em;margin:8px 0}.partners-v2-catalogue-grid{display:grid;grid-template-columns:repeat(3,1fr);gap:10px}.partners-v2-catalogue-grid article{padding:23px;border:1px solid var(--color-border);border-radius:16px}.partners-v2-catalogue-grid article>span{font-size:12px;font-weight:700;color:var(--color-brand);letter-spacing:.1em}.partners-v2-catalogue h3{font-size:var(--text-card);margin:9px 0}.partners-v2-catalogue p{font-size:var(--font-size-sm);line-height:1.6;color:var(--color-text-muted);min-height:78px}.partners-v2-cta{display:flex;justify-content:space-between;align-items:center;gap:30px;margin:55px 0;padding:28px 30px;background:#142c29;color:var(--color-white);border-radius:16px}.partners-v2-cta h2{font-size:var(--text-section);letter-spacing:-.02em;margin:7px 0}.partners-v2-cta p{max-width:650px;color:#c5d3d0;font-size:var(--font-size-sm);line-height:1.6;margin:0}.partners-v2-cta .eyebrow{color:#9ed0c7}@media(max-width:800px){.partners-v2-hero,.partners-v2-flow{grid-template-columns:1fr}.partners-v2-roles,.partners-v2-catalogue-grid{grid-template-columns:1fr}.partners-v2-roles p,.partners-v2-catalogue p{min-height:0}.partners-v2-cta{display:block}.partners-v2-cta .btn{margin-top:20px}}
      `}</style>
    </main>
  );
}
