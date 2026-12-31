import type { Metadata } from "next";
import Link from "next/link";
import { LegalPage } from "@/components/legal-page";
import { LEGAL_TEXTS_APPROVED } from "@/lib/legal/status";

export const metadata: Metadata = { title: "Política de Privacidade | MozEmpresas", description: "Como o MozEmpresas recolhe, usa e protege dados pessoais.", robots: { index: LEGAL_TEXTS_APPROVED, follow: true } };

export default function PrivacyPage() {
  return <LegalPage title="Política de Privacidade">
    <h2>1. Responsável</h2>
    <p>A ALINVEST opera o MozEmpresas e é responsável pelos dados pessoais tratados no portal.</p>
    <h2>2. Dados que recolhemos</h2>
    <ul>
      <li><strong>Conta:</strong> nome, email, tipo de conta e estado. A password é guardada de forma cifrada pelo serviço de autenticação.</li>
      <li><strong>Empresa:</strong> nome, descrição, localização, contactos, imagens, ofertas e membros da equipa.</li>
      <li><strong>Actividade:</strong> pedidos, candidaturas, avaliações, mensagens de contacto, atendimentos, notificações e registos guardados.</li>
      <li><strong>Pagamentos:</strong> valor, referência, estado, número de telefone usado no pagamento móvel e comprovativos enviados.</li>
      <li><strong>Utilização:</strong> visitas a perfis, cliques e visualizações de publicidade, associados a um identificador aleatório guardado no navegador e, com sessão iniciada, à conta.</li>
      <li><strong>Segurança:</strong> registos técnicos e um controlo do número de pedidos para impedir abusos.</li>
    </ul>
    <h2>3. Para que usamos os dados</h2>
    <p>Para prestar os serviços pedidos, permitir contactos entre utilizadores, processar contratações, responder a pedidos, moderar conteúdos, medir a utilização e a publicidade e proteger o portal.</p>
    <h2>4. Quem pode ver</h2>
    <ul>
      <li>Os perfis de empresa, ofertas e oportunidades publicados são visíveis para qualquer pessoa.</li>
      <li>Ao enviar uma candidatura, a entidade publicadora vê o nome, o email da conta, a nota e os contactos da empresa escolhida.</li>
      <li>Num pedido do marketplace, comprador e vendedor vêem os dados necessários à negociação.</li>
      <li>As avaliações são publicadas sem o nome do autor.</li>
      <li>A equipa interna acede apenas às áreas permitidas pelo seu cargo.</li>
      <li>Fornecedores de alojamento, base de dados, email e pagamentos tratam dados para prestar o respectivo serviço, podendo fazê-lo fora de Moçambique.</li>
    </ul>
    <h2>5. Verificação de passwords</h2>
    <p>Ao criar ou mudar uma password, verificamos se consta de fugas de dados conhecidas. É enviado apenas um fragmento de um código derivado da password, nunca a password.</p>
    <h2>6. Navegador</h2>
    <p>Usamos cookies indispensáveis para manter a sessão e armazenamento local para o identificador aleatório de medição. Pode apagá-los nas definições do navegador.</p>
    <h2>7. Conservação</h2>
    <p>Os dados são mantidos enquanto a conta existir ou forem necessários para os fins indicados. Os registos financeiros, de moderação e de segurança podem ser conservados por mais tempo quando a lei ou a defesa de direitos o exigir.</p>
    <h2>8. Os seus direitos</h2>
    <p>Pode consultar e corrigir os seus dados na área «A minha conta», desactivar a conta ou pedir a sua eliminação. Para outros pedidos sobre dados pessoais, use a página de <Link href="/contactos">Contactos</Link>.</p>
  </LegalPage>;
}
