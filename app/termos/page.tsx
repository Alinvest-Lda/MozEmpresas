import type { Metadata } from "next";
import Link from "next/link";
import { LegalPage } from "@/components/legal-page";
import { LEGAL_TEXTS_APPROVED } from "@/lib/legal/status";

export const metadata: Metadata = { title: "Termos de Utilização | MozEmpresas", description: "Condições de utilização do portal MozEmpresas.", robots: { index: LEGAL_TEXTS_APPROVED, follow: true } };

export default function TermsPage() {
  return <LegalPage title="Termos de Utilização">
    <h2>1. O portal</h2>
    <p>O MozEmpresas é operado pela ALINVEST. Permite apresentar empresas, produtos e serviços, publicar oportunidades, estabelecer contactos comerciais e contratar serviços e publicidade do portal.</p>
    <h2>2. Conta</h2>
    <p>Quem cria uma conta deve indicar dados verdadeiros, manter a password em segurança e agir em nome de uma empresa apenas quando estiver autorizado. O titular de uma empresa decide quem tem acesso à sua gestão.</p>
    <h2>3. Conteúdos publicados</h2>
    <p>Cada utilizador é responsável pelo que publica, incluindo textos, imagens, preços e documentos, e deve ter o direito de os usar. Não são permitidos conteúdos falsos, enganosos, ofensivos, ilegais ou que revelem dados pessoais de terceiros sem fundamento.</p>
    <p>A equipa pode ocultar, suspender ou arquivar conteúdos que contrariem estes termos. As decisões de moderação ficam registadas com a respectiva justificação.</p>
    <h2>4. Negócios entre utilizadores</h2>
    <p>Os pedidos feitos no marketplace registam o interesse e o andamento da negociação. O contrato, a facturação, o pagamento, a entrega e a garantia são acordados directamente entre comprador e vendedor. O MozEmpresas não é parte nesses negócios.</p>
    <h2>5. Oportunidades e candidaturas</h2>
    <p>As condições de cada oportunidade são definidas pela entidade que a publica, que também analisa e decide as candidaturas. Ao participar, o candidato aceita partilhar com essa entidade os dados indicados na <Link href="/privacidade">Política de Privacidade</Link>.</p>
    <h2>6. Avaliações</h2>
    <p>Só um comprador com um pedido concluído pelo vendedor pode avaliar a empresa. As avaliações devem descrever uma experiência real.</p>
    <h2>7. Serviços pagos, créditos e publicidade</h2>
    <p>O preço, a duração e as condições são apresentados antes da contratação. Os créditos servem para contratar serviços e publicidade dentro do portal. As campanhas podem depender de aprovação dos conteúdos. Os pedidos de cancelamento ou reembolso são analisados pela equipa através da Central de Suporte.</p>
    <h2>8. Disponibilidade</h2>
    <p>O portal pode sofrer interrupções para manutenção ou por motivos alheios à ALINVEST. A informação publicada por terceiros deve ser confirmada antes de decisões comerciais.</p>
    <h2>9. Encerramento da conta</h2>
    <p>O utilizador pode desactivar a conta ou pedir a sua eliminação na área «A minha conta». Podem ser conservados os registos necessários para obrigações legais, financeiras ou de segurança.</p>
    <h2>10. Contacto</h2>
    <p>As questões sobre estes termos podem ser enviadas pela página de <Link href="/contactos">Contactos</Link>.</p>
  </LegalPage>;
}
