# M-Pesa C2B — revisão de alinhamento e configuração manual

Data: 29 de Novembro de 2026  
Fonte técnica de referência: `Guia_Configuracao_C2B_MPesa.pdf`, Sandbox, Novembro de 2026.

## 1. Resultado da revisão

A implementação existente já seguia parte do contrato C2B: geração do Bearer a partir de API Key/Public Key, pedido Single Stage, referências de correlação, consulta de estado e prevenção de reenvio após resultado incerto. Contudo, vários parâmetros estavam presos ao código ou às variáveis de ambiente do Supabase, e o painel de teste apresentava MSISDN, montante e shortcode fixos.

A nova página de Super Admin permite configurar manualmente ambiente, URL base, portas, caminhos, Origin, shortcode, Response URL, timeout e parâmetros do teste Sandbox. O checkout dos serviços da plataforma e a reconciliação de estado passam a obter a configuração de runtime através de RPC restrito ao service_role; a função de teste Sandbox também usa os mesmos parâmetros guardados. API Key e Public Key são guardadas no Supabase Vault; a interface só recebe indicadores de presença e nunca recebe os valores secretos de volta.

## 2. Matriz de alinhamento com o guia

| Requisito do guia | Estado no código |
|---|---|
| C2B Single Stage, POST, porta 18352 | Configurável; valor inicial alinhado |
| Query Transaction Status, GET, porta 18353 | Configurável; valor inicial alinhado |
| Paths oficiais | Configuráveis; valores iniciais alinhados |
| Origin | Configurável; valor inicial `developer.mpesa.vm.co.mz` |
| API Key e Public Key | Guardadas no Supabase Vault; nunca devolvidas à interface |
| Service Provider Code | Configuração manual; não assumir o exemplo 171717 como shortcode real |
| MSISDN e montante de teste | Configuração manual; não ficam fixos no Edge Function |
| SSL | Sandbox aceita HTTP conforme os exemplos `setSsl(false)`; produção exige HTTPS |
| ThirdPartyReference | Gerada por tentativa e usada na consulta de estado |
| QueryReference | A consulta de teste usa ThirdPartyReference, uma das três formas admitidas pelo guia |
| Response URL | Campo configurável para registar o endpoint no Developer Portal |
| Callback HTTP e resposta de confirmação | **Por concluir**: existe auditoria/RPC de callbacks para fluxos específicos, mas não foi localizado um listener HTTP C2B geral no código versionado |
| Produção | Não habilitada por esta alteração; host, portas e shortcode oficiais de produção não constam do guia e têm de ser confirmados com a Vodafone |

## 3. Segurança da configuração

- A tabela de configuração e a auditoria ficam no schema privado, sem acesso directo por `anon`, `authenticated` ou `service_role`.
- A escrita e leitura administrativa passam por RPCs com validação explícita de membro activo `super_admin`.
- API Key e Public Key são guardadas através de `vault.create_secret` / `vault.update_secret`; a tabela guarda apenas os identificadores dos segredos.
- O RPC de runtime, executável apenas por `service_role`, obtém os valores desencriptados para o serviço de pagamento. Não existe endpoint de leitura de segredos para o browser.
- Alterar uma credencial deixa o campo em branco na leitura seguinte; o Super Admin só vê se está configurada.
- A configuração do gateway já não depende de `MPESA_API_KEY`, `MPESA_PUBLIC_KEY`, `MPESA_API_BASE_URL`, portas, Origin ou shortcode nas variáveis de hosting para o fluxo do teste Sandbox. As credenciais de infraestrutura do Supabase necessárias para a Edge Function continuam a ser necessárias.

## 4. Lacuna importante: callback

O guia descreve um callback que recebe `input_OriginalConversationID`, `input_ThirdPartyReference`, `input_TransactionID`, `input_ResultCode` e `input_ResultDesc`, entre outros campos, e exige uma resposta com `output_OriginalConversationID`, `output_ResponseCode=0`, `output_ResponseDesc` e `output_ThirdPartyConversationID`.

A revisão encontrou a tabela `credit_payment_callback_events` e RPCs de auditoria/idempotência, além de rotinas de confirmação de pagamentos. Não foi encontrado, porém, um endpoint HTTP C2B geral que receba o callback, valide a correlação, obtenha montante e shortcode da tentativa original, encaminhe para o processador correcto e devolva a confirmação exigida. A Response URL pode ser preenchida na nova página, mas isso não cria nem publica o listener. Não registar ainda uma URL como se o callback estivesse operacional.

## 5. Limites desta alteração

- A migration, a página e a Edge Function foram alteradas no repositório; isso não aplica a migration ao projecto Supabase nem publica a Edge Function.
- Não foi enviada qualquer cobrança nem feito teste com dinheiro real.
- A documentação fornecida é exclusivamente Sandbox. Não preencher dados de produção com valores de exemplo.
- Antes do go-live, concluir listener/callback, testar Query Transaction Status com TransactionID, ThirdPartyReference e ConversationID, validar cenários de cancelamento/saldo insuficiente/duplicado/timeout e obter os parâmetros oficiais de produção.
