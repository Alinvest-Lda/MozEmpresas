# CRM empresarial — contactos partilhados

O CRM empresarial permite a uma organização gerir uma base institucional de contactos partilhada pela equipa, com atribuição de responsável, pipeline comercial e histórico de interacções.

## Permissões e privacidade
- Os contactos pertencem à empresa, não à conta pessoal de quem os registou.
- Os membros da empresa podem consultar os registos partilhados.
- Apenas proprietário, administrador e operador podem criar contactos, alterar estados e registar interacções.
- A atribuição de responsável só aceita membros da própria empresa.
- Contactos e histórico ficam isolados por empresa através de Row Level Security.
- Empresas arquivadas não podem receber alterações.
- O email é único por empresa quando fornecido.
- Os dados não são expostos na rede profissional individual nem comercializados pela plataforma.

## Pipeline
Novo, Contactado, Qualificado, Proposta, Convertido e Perdido. Cada alteração de estado é registada no histórico.

## Operação de relacionamento
- Criar e corrigir os dados do contacto, incluindo organização, função, origem, responsável e notas internas.
- Alterar o estado do pipeline através da RPC transaccional, que regista a mudança no histórico.
- Registar chamadas, emails, reuniões, mensagens e notas.
- Associar uma próxima acção a cada interacção, guardada em hora local de Maputo e normalizada para UTC.
- Consultar a fila cronológica de seguimentos, com identificação dos que estão em atraso e ligação directa ao contacto.
- O histórico e os lembretes mantêm-se no âmbito da empresa seleccionada e respeitam as políticas RLS existentes.

## Interface
A área fica disponível em /dashboard/contactos para utilizadores com permissões de gestão numa empresa activa. A subscrição e limites comerciais devem ser integrados após validação do modelo de negócio; não foram definidos preços.
