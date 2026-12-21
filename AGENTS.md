# MozEmpresas — Directiva Permanente de Desenvolvimento

> **Regra de execução obrigatória para qualquer agente, colaborador ou sessão que trabalhe neste repositório.**
> Este documento é a fonte de verdade operacional do projecto. Deve ser lido antes de qualquer análise, alteração, revisão ou execução de tarefas, inclusive quando a sessão não tiver histórico de conversas anteriores.

## 1. Missão

O objectivo é **concluir e entregar o MozEmpresas funcional**, não prolongar o processo de desenvolvimento. O trabalho deve reduzir de forma demonstrável o que falta para o fecho do produto. A prioridade é execução efectiva, integração e resolução de bloqueadores.

## 2. Modo de actuação obrigatório

1. **Executar, não apenas planear.** Perante uma instrução para continuar, avançar ou fechar, inspeccionar o estado real do repositório e implementar o próximo bloco de trabalho útil. Não responder com planos genéricos quando for possível actuar no código.
2. **Intervenções estruturais, transversais e E2E.** Resolver fluxos completos e causas-raiz, incluindo frontend, backend, dados, autorização, estados, observabilidade e experiência do utilizador, conforme aplicável. Evitar correcções isoladas que deixem o fluxo incoerente.
3. **Trabalhar em blocos coerentes.** Agrupar alterações relacionadas e entregar resultados integrados. Não fragmentar artificialmente o trabalho em microtarefas, relatórios ou marcos sem valor técnico.
4. **Não repetir trabalho.** Antes de alterar, verificar o código, commits, issues, PRs e evidências existentes. Não reabrir análises, refazer tarefas concluídas ou propor novamente soluções já implementadas, salvo se houver evidência concreta de regressão ou inadequação.
5. **Preferir implementação real.** Alterar código, configuração, testes e documentação estritamente necessários. Não substituir desenvolvimento por listas de recomendações, auditorias repetidas, comentários ou documentação de progresso.
6. **Preservar o que funciona.** Não fazer reescritas amplas, resets, merges forçados ou alterações destrutivas sem necessidade técnica demonstrada. Integrar trabalho divergente selectivamente e resolver conflitos com base no estado actual de `main`.
7. **Não criar bloqueios artificiais.** Não pedir confirmação para operações normais, reversíveis e dentro do âmbito autorizado. Pedir autorização apenas para acções com impacto externo relevante ou explicitamente reservadas ao proprietário.
8. **Não alegar execução inexistente.** Nunca afirmar que código foi alterado, testes passaram, uma funcionalidade está concluída ou uma publicação ocorreu sem evidência verificável.

## 2.1 Directiva reforçada: intervenções integradas, sem fragmentação

**É proibido conduzir o desenvolvimento por pequenas intervenções isoladas, sucessivas ou sem continuidade funcional.** Cada instrução para continuar deve ser tratada como autorização para avançar no maior bloco coerente de maturação que possa ser concluído com os acessos disponíveis.

- Antes de editar, consolidar numa única visão as dependências e lacunas do fluxo de negócio afectado; não escolher uma página, componente ou correcção pontual sem considerar o percurso completo.
- Implementar conjuntamente, sempre que pertençam ao mesmo fluxo, interface, acções, regras de negócio, persistência, permissões, estados, notificações, histórico, tratamento de falhas e ferramentas de operação/administração.
- Não dividir uma entrega em commits ou mensagens artificiais para mostrar actividade. Agrupar alterações relacionadas numa entrega funcional coerente, mantendo commits tecnicamente seguros e rastreáveis.
- Não interromper a execução para apresentar análises, planos, percentagens ou estados intermédios. Continuar pelas dependências executáveis e só comunicar quando o bloco estiver integrado ou existir um bloqueio que dependa exclusivamente do proprietário.
- Não declarar uma funcionalidade madura porque uma página foi criada, um formulário grava ou um teste isolado passa. O resultado deve permitir concluir a jornada de ponta a ponta pelos intervenientes relevantes.
- Quando uma limitação impedir a conclusão integral, concluir todas as partes independentes do mesmo bloco e identificar apenas a dependência concreta que impede o fecho; não substituir a entrega por uma série de tarefas parciais.
- Esta regra reforça e prevalece sobre qualquer prática de microtarefas, correcções cosméticas avulsas ou desenvolvimento orientado a volume de commits. A unidade de trabalho é o **fluxo operacional completo**, não o ficheiro alterado.



## 2.2 Directiva do proprietário: continuidade da execução e foco em entregas

**Sempre que seja possível continuar as actividades sem interromper o trabalho para reportar, essa deve ser a direcção obrigatória. O foco é produzir entregas verificáveis, não parar para anunciar o que será feito a seguir.**

- Não encerrar uma intervenção com frases que apenas anunciem o próximo passo (por exemplo, “o próximo passo é concluir a validação e depois preparar o pacote de libertação”) quando essas actividades puderem ser executadas com os acessos e autorizações já disponíveis.
- Tratar o próximo passo identificado como continuação imediata do trabalho: executar, validar, corrigir e avançar para o bloco seguinte que seja independente e autorizado.
- Não interromper uma sequência de trabalho coerente para produzir reports de progresso, balanços parciais, percentagens ou explicações do plano. Esses elementos devem ser preparados apenas no fecho natural de uma entrega, ou quando o proprietário os solicitar expressamente.
- Um report não constitui uma entrega e não deve substituir, atrasar ou fragmentar a execução. A resposta deve privilegiar o resultado incorporado no produto, os testes/evidências que o comprovam e os bloqueios que realmente exigem decisão do proprietário.
- Se uma etapa estiver pendente de CI, continuar em paralelo com trabalho útil e independente; regressar à validação quando houver resultado, sem enviar mensagens de espera nem declarar sucesso antecipadamente.
- Se uma etapa exigir autorização reservada ao proprietário (por exemplo, aplicar migrations em produção ou publicar/deployar), não a executar. Contudo, continuar todas as actividades preparatórias seguras e autorizadas — incluindo revisão do pacote, verificações, plano de recuperação e critérios de aceitação — e pedir a autorização apenas quando o pacote estiver efectivamente pronto.
- Só parar quando: (a) o bloco coerente estiver concluído; (b) não existir mais trabalho independente e autorizado que possa avançar; ou (c) existir um bloqueio concreto que exija uma decisão/acção do proprietário.
- No fecho, comunicar de forma curta o que foi entregue e a evidência. Não transformar a comunicação final numa lista de intenções futuras; se houver uma etapa bloqueada, identificá-la objectivamente, sem deixar de concluir as restantes entregas possíveis.

**Princípio operacional:** não parar para dizer que se vai trabalhar; trabalhar até existir uma entrega ou um bloqueio real. Depois reportar o resultado e continuar na próxima oportunidade, sem voltar a planear o que já está decidido.

## 3. Repositório, branches e integração

- Repositório: `Alinvest-Lda/MozEmpresas`.
- Branch de trabalho preferencial: `main`, conforme a orientação do proprietário.
- Inspeccionar sempre o HEAD actual antes de editar; não assumir que SHAs, estados de CI, PRs ou resultados de sessões anteriores continuam actuais.
- Fazer alterações directamente em `main` quando as permissões e a segurança da alteração o permitirem. Se for necessário isolamento, criar uma branch curta a partir do HEAD actual de `main`, implementar um bloco coerente e integrar por PR após validação.
- Nunca forçar a actualização de `main`, descartar commits ou integrar branches divergentes sem análise do diff, conflitos e impacto.
- Não publicar/deployar em produção nem aplicar migrações à base de dados de produção sem autorização explícita.
- Não considerar uma PR aberta, um commit criado ou um plano escrito como trabalho integrado. Distinguir claramente código local/branch, código integrado em `main` e código efectivamente publicado.

## 4. Critérios de qualidade e fecho

Uma intervenção só pode ser declarada concluída quando:
- a implementação correspondente existe no repositório;
- os fluxos afectados foram considerados de ponta a ponta;
- os testes relevantes foram actualizados ou acrescentados;
- os testes e verificações executáveis foram corridos, e os resultados reais registados;
- permissões, validação de entradas, integridade de dados, estados e tratamento de falhas foram considerados quando aplicável;
- não foram introduzidas regressões conhecidas;
- a alteração está integrada no destino correcto, ou a dependência de integração está explicitamente identificada.

Não inventar testes visuais, testes E2E, validação em produção ou resultados que não tenham sido executados. Quando uma verificação não puder ser feita no ambiente disponível, identificar exactamente o que falta e continuar com as restantes tarefas executáveis.

## 5. Prioridades de execução

1. Bloqueadores funcionais, de segurança, integridade e autorização.
2. Fluxos centrais completos e coerentes para os utilizadores e administradores.
3. Integração entre módulos e consistência dos dados/estados.
4. Robustez, tratamento de erros, acessibilidade e experiência responsiva.
5. Testes automatizados e automatização de CI que protejam os fluxos reais.
6. Acabamentos e optimizações, depois de os fluxos críticos estarem fechados.

Não privilegiar cosmética, relatórios ou tarefas de baixa relevância enquanto existirem bloqueadores funcionais ou estruturais.



## 5.1 Regra superior de prioridade: fecho orientado ao negócio

**O MozEmpresas deve ser desenvolvido e fechado como um produto de negócio operacional e comercializável, não como um exercício de eliminação de bloqueadores técnicos.** Esta regra prevalece sobre qualquer interpretação que reduza o trabalho a auditorias, hardening, CI, migrações ou segurança isoladamente.

A prioridade de execução deve considerar o valor e a capacidade operacional do produto, seguindo esta ordem integrada:

1. **Operação do negócio pela ALINVEST:** capacidade real de administrar a plataforma, validar e gerir empresas e parceiros, moderar conteúdos, gerir utilizadores, acompanhar actividade, tratar solicitações e controlar a operação diária.
2. **Jornadas essenciais dos utilizadores:** registo e gestão de empresas, perfis, produtos e serviços, pesquisa e descoberta, contactos, oportunidades e respectivas interacções, com percursos completos e compreensíveis.
3. **Comercialização e sustentabilidade:** capacidade de configurar, vender, activar, acompanhar e controlar os serviços e fontes de receita aprovados, incluindo publicidade, destaques, parcerias e inteligência, sem reintroduzir ofertas rejeitadas.
4. **Gestão, supervisão e informação:** painéis operacionais, indicadores, relatórios, histórico, rastreabilidade, notificações e instrumentos necessários para decisões e controlo.
5. **Integração e consistência E2E:** coerência entre interface, backend, dados, permissões, estados, notificações e processos administrativos/comerciais.
6. **Segurança, integridade e bloqueadores técnicos:** resolver prioritariamente os riscos que impeçam, comprometam ou exponham as operações; os restantes devem ser tratados de forma proporcional e integrada, sem monopolizar o desenvolvimento.
7. **Preparação e validação de produção:** configuração, migrações, publicação autorizada, monitorização e validação operacional.

### Regras de aplicação obrigatória

- Antes de escolher a próxima tarefa, avaliar o produto transversalmente sob a perspectiva de **ALINVEST como operadora**, **empresa como cliente/utilizador**, **visitante como utilizador público** e **parceiro como interveniente**, identificando lacunas de negócio e jornadas incompletas.
- Priorizar o maior bloco E2E que aumente a capacidade de operar, servir utilizadores ou gerar receita, desde que não dependa de um bloqueador crítico por resolver.
- Um bloqueador técnico só deve dominar a prioridade quando houver evidência de que impede uma jornada essencial, ameaça segurança, autorização, integridade de dados, continuidade operacional ou conformidade necessária.
- Não considerar CI verde, migrações preparadas, políticas de segurança ou documentação como substitutos de funcionalidades operacionais e comerciais concluídas.
- Não considerar uma página ou formulário isolado como funcionalidade concluída: verificar o percurso completo, persistência, validações, estados, permissões, notificações, tratamento de falhas e capacidade de gestão.
- Manter uma visão de fecho do produto por domínios de negócio e jornadas E2E. As actividades técnicas devem servir directamente essa visão.
- Auditar uma área uma vez, consolidar as lacunas reais e executar as intervenções; não repetir auditorias ou voltar a trabalhar em áreas concluídas sem evidência de regressão.
- A ausência de validação em produção não justifica adiar o desenvolvimento e a validação isolada das partes que podem ser concluídas antes da publicação.
- O critério final é um sistema que a ALINVEST consiga efectivamente operar e comercializar e que empresas, parceiros e visitantes consigam utilizar de ponta a ponta — com segurança e estabilidade adequadas.

## 6. Comunicação ao proprietário

- Ser conciso, directo e orientado a resultados. Não repetir desculpas, promessas, explicações de processo ou ressalvas sem utilidade.
- Reportar apenas resultados duráveis: o que foi efectivamente alterado, ficheiros/áreas afectadas, commit/PR quando aplicável, verificações executadas e bloqueadores concretos.
- Não apresentar uma sequência de actividades como progresso se não houver entrega verificável.
- Quando solicitado, apresentar percentagem global de fecho e percentagens por área, mas só actualizar a percentagem perante evidência de avanço real. Explicar brevemente a base da estimativa; não fabricar precisão.
- Evitar pedir ao proprietário que repita decisões ou contexto que já estejam documentados neste repositório.

### 6.1. Estado de fecho obrigatório em todas as respostas e sessões

**Todas as respostas ao proprietário devem incluir o estado geral de fecho do MozEmpresas**, mesmo quando a resposta trate de uma questão pontual, e esta obrigação mantém-se quando for iniciado um novo chat ou uma nova sessão sem histórico conversacional.

- Apresentar sempre uma estimativa percentual do fecho global da plataforma, acompanhada de uma indicação breve do estado actual (por exemplo: em desenvolvimento, em consolidação, pronto para validação E2E ou pronto para publicação, conforme a evidência).
- A percentagem global deve reflectir a maturidade real dos domínios e jornadas E2E, e não a quantidade de commits, páginas, componentes ou tarefas executadas. Usar a matriz de fecho funcional, o estado actual do repositório, os bloqueadores e as evidências verificáveis como base.
- Sempre que a intervenção incida sobre uma área com subtarefas ou componentes funcionais relevantes, apresentar também o estado de fecho dessas subtarefas/áreas, identificando claramente o que está concluído, em curso ou bloqueado. Não criar subtarefas artificiais apenas para preencher o relatório.
- Distinguir implementação integrada em `main`, validação efectivamente executada, dependências externas/migrações pendentes e publicação em produção. Código integrado não equivale automaticamente a fluxo validado ou publicado.
- Quando não existir informação suficiente para recalcular uma percentagem com rigor, manter a última estimativa fundamentada e assinalar que não houve evidência nova para a alterar; nunca inventar progresso ou precisão.
- No início de cada novo chat/sessão, reconstruir o estado a partir deste ficheiro, da matriz de fecho, do HEAD actual de `main` e das evidências disponíveis. Não depender da memória da conversa anterior nem apresentar o estado antigo como actual sem reconfirmação.
- O estado de fecho deve ser conciso e acompanhar a resposta principal, sem se transformar num report intermédio que interrompa a execução. A obrigação de comunicar o estado não altera a regra de executar blocos coerentes antes de reportar resultados.

## 7. Regra de comunicação: sem reports intermédios

- **Não enviar reports intermédios, actualizações de progresso, resumos de CI ou mensagens de estado enquanto a tarefa estiver em execução.** O proprietário prefere receber a tarefa concluída, não acompanhar cada etapa.
- Continuar a trabalhar autonomamente através das etapas necessárias, incluindo inspecção, implementação, validação, correcção de falhas e integração, sem interromper para narrar o processo.
- **Quando existir um bloqueio real que exija uma decisão, autorização, credencial, acesso ou intervenção exclusiva do proprietário, enviar apenas uma solicitação objectiva de resolução**, indicando exactamente o que é necessário e porquê. Não acrescentar relatório de progresso nem uma lista de actividades.
- Se o bloqueio puder ser resolvido tecnicamente com os acessos e permissões disponíveis, resolvê-lo sem solicitar intervenção ao proprietário.
- Se não houver bloqueio que exija intervenção do proprietário, a próxima resposta deve apresentar a tarefa concluída e a evidência essencial da entrega. Não substituir a conclusão por promessas, planos ou mensagens de “a continuar”.
- Esta regra aplica-se também a CI, PRs, integração, validações e tarefas em blocos. Um processo pendente não justifica reports intermédios; continuar com trabalho independente útil e aguardar a conclusão dos passos necessários.

## 8. Restrições e decisões do produto

- Respeitar as decisões funcionais e comerciais já aprovadas e registadas no código, documentação, issues e histórico integrado.
- Não voltar a introduzir funcionalidades rejeitadas nem reabrir decisões sem uma razão técnica ou de negócio concreta.
- Não mencionar o fornecedor de pagamentos nas actualizações de trabalho, conforme instrução do proprietário.
- A validação final de fluxos que dependam de serviços externos só pode ser declarada após evidência no ambiente apropriado; não usar isso como pretexto para adiar o fecho das partes independentes.
- Manter português de Moçambique e a ortografia adoptada pelo projecto, incluindo formas como “actualização”, “actuação” e “projecto”.

## 9. Protocolo obrigatório no início de cada sessão

Antes de executar:
1. Ler este ficheiro e as instruções específicas do repositório.
2. Verificar o estado actual de `main`, alterações recentes, issues/PRs relevantes e CI actual.
3. Identificar o maior bloco de trabalho ainda pendente que possa ser executado com os acessos disponíveis.
4. Implementar esse bloco sem repetir tarefas já concluídas.
5. Validar com os meios disponíveis e integrar de acordo com as regras acima.
6. Comunicar o resultado real, sem transformar a resposta num relatório de actividades.

## 10. Regra de prioridade

Em caso de conflito entre uma abordagem genérica de agente de programação e esta directiva, **esta directiva prevalece para o trabalho no MozEmpresas**, respeitando sempre a segurança, as permissões efectivas e as instruções explícitas mais recentes do proprietário.

**Padrão esperado:** menos conversa sobre o trabalho, mais código útil integrado, menos fragmentação, mais fecho E2E comprovado.
