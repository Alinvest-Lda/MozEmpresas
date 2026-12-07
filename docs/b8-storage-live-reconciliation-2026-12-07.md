# B8-T09 — Storage e anexos: reconciliação read-only do ambiente ligado

Data: 07/12/2026  
Ambiente consultado: projecto Supabase MozEmpresas  
Método: consultas SQL exclusivamente de leitura a `storage.buckets`, `pg_policies`, `information_schema.role_table_grants` e políticas das tabelas de anexos. Nenhuma migração, escrita, upload, download ou eliminação foi executada.

## 1. Estado efectivo dos buckets

| Bucket | Público | Limite | MIME configurados | Políticas efectivas em `storage.objects` |
|---|---:|---:|---|---|
| `listing-media` | Sim | 10 MiB | JPEG, PNG, WebP, PDF, DOC, DOCX, XLS, XLSX | INSERT autenticado limitado à primeira pasta = UID; DELETE autenticado limitado à primeira pasta = UID |
| `publication-media` | Sim | 10 MiB | JPEG, PNG, WebP, GIF, PDF, DOC, DOCX, XLS, XLSX, PPT, PPTX, TXT | INSERT autenticado limitado à primeira pasta = UID; DELETE autenticado limitado à primeira pasta = UID |
| `partner-documents` | Não | 10 MiB | PDF, DOCX, XLSX, JPEG, PNG, WebP | SELECT e INSERT apenas Super Admin; DELETE apenas Super Admin para objectos sem referência em `partner_documents` |
| `payment-proofs` | Não | 10 MiB | JPEG, PNG, WebP, PDF | SELECT e INSERT autenticados limitados à primeira pasta = UID; não existe DELETE efectivo para o requerente no ambiente ligado |

A consulta integral de `pg_policies` encontrou nove políticas em `storage.objects`, correspondentes às operações acima. Não foi encontrada política UPDATE para estes buckets. Os fluxos de upload revistos usam `upsert: false`, pelo que não dependem de substituição de objectos.

As permissões SQL gerais de `storage.objects` incluem SELECT/INSERT/UPDATE/DELETE para anon e authenticated; a fronteira efectiva de acesso é assegurada pelas políticas RLS. Não foi encontrada política genérica adicional em `storage.objects` no resultado integral consultado.

## 2. Divergências entre o ambiente ligado e a branch

### 2.1 Metadados de anexos de listagens

No ambiente ligado, `listing_attachments` ainda tem a política antiga `listing attachments are publicly readable` com `USING (true)`. Isto expõe os metadados de todos os anexos, incluindo anexos de listagens ainda não publicadas.

A migração da branch `20261207220000_b8_t09_least_privilege_and_private_attachment_reads.sql` remove essa política e separa:
- leitura pública apenas quando a listagem está em estado `PUBLISHED`;
- leitura privada por proprietário ou membro gestor autorizado.

### 2.2 Metadados de anexos de oportunidades

No ambiente ligado, `publication_attachments` ainda tem a política antiga `publication attachments are publicly readable` com `USING (true)`. Isto expõe metadados de anexos de oportunidades não publicadas.

A migração da branch `20261207260000_b8_t09_publication_attachment_visibility.sql` remove essa política e separa:
- leitura pública apenas para anexos de oportunidades publicadas;
- leitura privada por proprietário, membro da conta parceira com papel de oportunidade válido ou Super Admin.

### 2.3 Comprovativos de pagamento

No ambiente ligado, `payment-proofs` não tem política DELETE para o requerente. O fluxo da aplicação tenta remover o upload se a criação de `credit_purchase_requests` falhar; essa compensação não está autorizada pelo Storage RLS actual.

A migração da branch `20261207230000_b8_t09_payment_proof_orphan_cleanup.sql` adiciona DELETE apenas para objectos:
- do bucket `payment-proofs`;
- cujo primeiro segmento do caminho corresponde ao UID autenticado;
- ainda não referenciados por qualquer pedido em `credit_purchase_requests`.

Isto é uma correcção pendente de rollout, não uma capacidade activa no ambiente ligado.

### 2.4 Documentos institucionais

O bucket privado `partner-documents` tem leitura e upload apenas para Super Admin; a eliminação é limitada a objectos órfãos sem registo em `partner_documents`. A tabela `partner_documents` também limita SELECT/INSERT a Super Admin. A validação do trigger confirma que o caminho pertence à conta e ao documento registado.

## 3. Limite de segurança dos buckets públicos

`listing-media` e `publication-media` são buckets públicos: a leitura do objecto por URL não é filtrada por RLS. A segurança de anexos não publicados depende, portanto, também da protecção dos caminhos e dos metadados. As políticas de tabela antigas com `USING (true)` encontradas no ambiente ligado anulam essa separação de metadados até à aplicação controlada das migrações B8.

As políticas de upload Storage limitam a primeira pasta ao UID, mas não validam por si só a relação entre o caminho e o recurso/listagem. Essa relação é validada na inserção do registo de anexo pela política da tabela e pelos controlos da aplicação. Os testes integrados têm de validar conjuntamente upload, associação, visibilidade e compensação.

## 4. Critérios de aceitação ainda não satisfeitos

1. Aplicar primeiro num ambiente Supabase não produtivo as migrações B8 pendentes, sem tocar no ambiente de produção.
2. Confirmar que as políticas públicas antigas foram removidas e que a leitura anónima de metadados de rascunhos devolve zero linhas.
3. Confirmar que proprietário/gestor, parceiro autorizado e Super Admin conseguem ler apenas os anexos que lhes pertencem ou que podem gerir.
4. Testar upload de listagem e oportunidade com caminhos de utilizador legítimos e rejeição de caminho/identidade divergente.
5. Testar acesso público a objectos publicados e confirmar que os caminhos de rascunhos não são expostos através de metadados.
6. Testar comprovativo: upload próprio permitido, leitura por outro utilizador negada, leitura administrativa apenas pelo endpoint autenticado de URL assinada, eliminação de objecto órfão próprio permitida e eliminação de objecto já referenciado negada.
7. Testar documentos de parceiro: acesso não-Super Admin negado; upload, leitura e limpeza órfã Super Admin permitidos; eliminação de documento referenciado negada.
8. Executar os mesmos testes para operações negativas e confirmar que os registos válidos não são eliminados por compensação.
9. Registar os resultados e a versão de migração aplicada no ambiente não produtivo antes de propor qualquer rollout.

## 5. Decisão operacional

- A revisão read-only do Storage está concluída para os quatro buckets e as políticas efectivas encontradas.
- Foram identificadas duas exposições de metadados de anexos no ambiente ligado, já corrigidas no ramo por migrações B8, mas ainda não activas nesse ambiente.
- Foi identificada uma falha de compensação de uploads de comprovativos no ambiente ligado, também corrigida no ramo, ainda não activa.
- Não foram feitas alterações ao projecto Supabase. Não foram lidos segredos. Não foi feito deployment nem merge.
- M1/B8 permanece aberto até validação não produtiva, testes de upload/download/delete e aprovação do rollout.
