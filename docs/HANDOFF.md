# Handoff — Sistema de Agências Parceiras (Vay Agora)

Documento de entrega para a equipe que vai integrar este sistema a um sistema novo da Vay Agora.
Situação em 03/12/2026, SPEC versão 2.9, migrações até a `0018`.

> As regras de negócio estão em `docs/SPEC.md`, que é a fonte da verdade. O mapeamento do HubSpot está em `docs/HUBSPOT.md`.
> As regras que não podem ser quebradas estão resumidas em `CLAUDE.md`. Este documento explica **como o sistema está
> montado e onde ele toca outros sistemas**.

---

## 1. O que o sistema faz (em uma frase)

É um portal **somente de visualização**. As agências parceiras veem as próprias expedições, os passageiros, a
etapa de cada cliente, as comissões e o extrato de créditos. A equipe Vay confere os negócios do HubSpot e
conclui cada expedição. **Todo dado de negócio vem do HubSpot**; o sistema não lança venda, cliente nem valor.

| Quem | Vê | Pode fazer |
|---|---|---|
| Parceiro (agência) | Só os dados da própria agência (garantido por RLS no banco) | Nada além de ler |
| Vay (`profiles.role = 'vay'`) | Tudo | Criar expedição, sincronizar, concluir/reabrir expedição, aprovar negócio conjunto ("Marcar como passageiros"), conferir passageiro de negócio não sinalizado, "Mover para outra expedição", cadastrar parceiro/usuários/acordo |

## 2. Peças e onde estão

| Peça | Onde | Observação |
|---|---|---|
| Código | GitHub `vayagora/vayagenciasparceiras`, branch `main` | Next.js 15 (App Router, Server Components/Actions), TypeScript |
| Hospedagem | Vercel, publicação automática a cada push na `main` | `vercel.json` agenda a sincronização diária |
| Banco + login + arquivos | Supabase (Postgres, Auth, Storage) | Migrações em `supabase/migrations/0001…0018` |
| Fonte dos dados | HubSpot da Vay (portal 44656712), app privado/Service Key só de leitura | Cliente em `src/lib/hubspot.ts` |
| Visual | `src/app/tokens.css`, `src/app/globals.css`, fontes em `public/fonts/` (Nortica) | Design system Vay Agora |

### Mapa do código

```
src/lib/hubspot.ts     chamadas à API do HubSpot (negócios, contatos, empresas, objeto Créditos 0-410)
src/lib/sync.ts        sincronização HubSpot → Supabase (syncHubspot, syncCredits)
src/lib/matching.ts    vínculo negócio → expedição (agência + data + destino, tolerâncias, janela de 30 dias, "Mover")
src/lib/ledger.ts      abas Passageiros / A conferir / Conferidos, totais por negócio, ganhos
src/lib/pending.ts     refreshPending: grava os nomes pendentes que o parceiro vê (expedition_pending)
src/lib/commission.ts  taxas (3% aéreo, 3% hospedagem, 5% seguro), etapas do cliente
src/lib/balance.ts     extrato de créditos (saldo de trás para frente a partir do saldo do HubSpot)
src/lib/data.ts        sessão (requireSession/requireVay) e carregamento dos dados (buildWorld)
src/app/(app)/actions.ts  todas as gravações (Server Actions), sempre checando requireVay
src/app/api/cron/sync/route.ts  sincronização agendada (Vercel Cron, protegida por CRON_SECRET)
src/middleware.ts      exige login em tudo, exceto "/", /login, /auth, /esqueci-senha, cron, robots, og-image
src/app/(public)/      home pública de divulgação (noindex)
```

## 3. Banco de dados (Supabase)

- **Para recriar do zero:** rodar as migrações `0001` a `0018` **em ordem**. No pacote de entrega também há
  `instalar_banco_completo.sql`, com todas juntas na ordem certa.
- **Para consultar a estrutura final:** `supabase/schema_atual.sql` é a foto do esquema `public` depois da `0018`,
  gerada pelo `pg_dump`. Serve **só de referência**: não roda num projeto novo porque não inclui `auth`, `storage`
  e o gatilho em `auth.users`. Para instalar, use as migrações.
- **Regra da casa:** nunca editar uma migração já aplicada; criar a próxima (`0019_…`).

### Tabelas em uso

| Tabela | Conteúdo | Quem grava |
|---|---|---|
| `partners` | Agências. `afiliado` = nome exato da **Empresa** no HubSpot (é a chave do vínculo); saldo de créditos; caminho do acordo em PDF | Vay (tela Parceiros) e sincronização (saldo) |
| `profiles` | 1 por usuário do Auth: `role` (`vay`/`parceiro`), `partner_id` | Gatilho `on_auth_user_created` + convites |
| `expeditions` | Expedições: parceiro, cidade, aeroportos, início, dias; conclusão (`finished_at`, `finished_amount`) | Vay |
| `deals` | Espelho dos negócios do HubSpot (`hubspot_id`, etapa, trechos `legs` jsonb, valores voo/hotel/seguro, `signaled`, `afiliado`, `matched_expedition_id`, observação ao parceiro); escolha manual da Vay em `override_expedition_id`/`override_none`/`moved_by_name`/`moved_at` | Sincronização (a escolha manual, só a Vay) |
| `deal_passengers` | Contatos associados ao negócio (titular, comprador, passageiro) | Sincronização |
| `expedition_approvals` | Negócio conjunto aprovado pela Vay, com a composição de passageiros daquele momento | Vay |
| `expedition_reviews` | Passageiros "Conferidos" (negócio não sinalizado / não é da expedição) | Vay |
| `expedition_pending` | Nomes pendentes que o parceiro vê ("Pendências de lançamento") | `refreshPending` (servidor) |
| `credit_entries` | Extrato de créditos (objeto Créditos 0-410 do HubSpot) | Sincronização |
| `sync_runs` | Histórico das sincronizações | Sincronização |

**Tabelas antigas, sem uso no código** (da fase em que havia lançamento manual; mantidas por histórico):
`balance_entries`, `deal_notes`, `deal_cashback_history`, `deal_reviews`. Podem ser ignoradas na integração.

### Segurança (RLS)

Toda tabela tem RLS. As funções auxiliares são `is_vay()`, `my_partner_id()` e `my_afiliado()`. O parceiro lê só:
- os negócios **sinalizados** da própria agência (`deals.signaled and afiliado = my_afiliado()`);
- as expedições, os créditos, as aprovações e as pendências **da própria agência**.

O parceiro nunca grava nada. A Vay lê e grava tudo. As gravações feitas pelo servidor (sincronização, cron,
pendências) usam a `service_role` e passam por cima do RLS. Os testes de RLS estão em `test/rls.test.ts` e
sobem um Postgres local.

### Storage

Bucket privado `anexos` (migrações 0005/0006). Os acordos de parceria ficam em `acordos/<partner_id>/…`, e cada
parceiro lê só o seu. O acordo padrão é público, em `public/docs/regras-de-negocio-padrao.pdf`.

### Auth

- Sem cadastro aberto: o acesso é só por convite, feito pelas telas Parceiros/Equipe com a `service_role`.
- Os modelos de e-mail (convite e recuperação de senha) apontam para
  `{{ .SiteURL }}/auth/confirm?token_hash={{ .TokenHash }}&type=<invite|recovery>&next=/definir-senha`.
- Para promover alguém a Vay: `update profiles set role = 'vay' where email = '…';`

## 4. Variáveis de ambiente (Vercel → Settings → Environment Variables)

**Os valores não estão no repositório nem neste pacote, de propósito.** Peça-os ao responsável, ou gere novos.

| Variável | Para quê | Secreta? |
|---|---|---|
| `NEXT_PUBLIC_SUPABASE_URL` | URL do projeto Supabase | não |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | Chave pública (o RLS protege) | não |
| `SUPABASE_SERVICE_ROLE_KEY` | Servidor: sincronização, convites, pendências | **sim** |
| `NEXT_PUBLIC_SITE_URL` | Endereço público do sistema | não |
| `HUBSPOT_TOKEN` | Token do app privado / Service Key do HubSpot | **sim** |
| `CRON_SECRET` | Senha do `/api/cron/sync` (a Vercel envia sozinha) | **sim** |
| `NOTION_TOKEN` | Integração do Notion com acesso ao banco "Custo das milhas" (margem) | **sim** |
| `NOTION_MILES_DB` | ID do banco "Custo das milhas" (padrão no código) | não |
| `HUBSPOT_PORTAL_ID` | 44656712 (links para os negócios) | não |
| `HUBSPOT_WON_STAGES`, `HUBSPOT_OPEN_STAGES`, `HUBSPOT_LOST_STAGES` | Etapas do funil (ganho = `135525686` "Emissão Realizada") | não |
| `HUBSPOT_ORIGEM_PROP`, `HUBSPOT_ORIGEM_VALUE` | `origem_do_negocio` = "Agência parceira" | não |
| `HUBSPOT_TITULAR_LABEL`, `HUBSPOT_BUYER_LABEL`, `HUBSPOT_PASSENGER_LABEL` | Rótulos de associação negócio → contato | não |
| `HUBSPOT_PROP_OBS_PARCEIRO` | Campo "Observações para parceiro" do negócio | não |

Os valores padrão estão em `.env.example`.

**Escopos do token HubSpot (só leitura):** `crm.objects.deals.read`, `crm.objects.contacts.read`,
`crm.objects.companies.read` e `crm.objects.courses.read` (este último é o do objeto Créditos, 0-410).

## 5. Integração com o HubSpot (resumo; detalhes em `docs/HUBSPOT.md`)

- **Negócio da agência (sinalizado)** = "Origem do Negócio" = "Agência parceira" **+** Empresa associada com o
  mesmo nome do `partners.afiliado` (sem diferenciar acentos nem maiúsculas). Vale para qualquer etapa.
- **Não sinalizado** = negócio ganho ou em aberto que combina com uma expedição por destino e data, mas sem a
  sinalização. Só a Vay vê; ele não remunera.
- **Saldo de créditos** = propriedade `creditos_abertos` da Empresa. **Extrato** = registros do objeto Créditos
  (0-410) associados à Empresa.
- Endpoints usados: `/crm/v3/objects/{deals,contacts,companies,0-410}` (search e batch/read) e
  `/crm/v4/associations/...` (negócio→empresa, negócio→contato, empresa→créditos).
- **Frequência:** todo dia às 08:00 UTC (05:00 em Brasília), pelo Vercel Cron, ou pelo botão "Sincronizar agora" da Vay.
  Depois de sincronizar, roda `refreshPending`.
- **A sincronização sobrescreve o espelho:** negócio sinalizado que sumiu do HubSpot é apagado do banco. A escolha
  manual ("Mover") e as aprovações e conferências da Vay ficam em colunas e tabelas próprias e não se perdem.

## 6. Regras de negócio essenciais (para não quebrar na integração)

1. Comissão só existe para negócio **ganho**, **sinalizado** e **vinculado a uma expedição**, sem pendência:
   3% aéreo, 3% hospedagem, 5% seguro. É paga em créditos e contada **uma vez por negócio**, nunca por passageiro.
2. Vínculo automático = agência + data + destino, com tolerâncias (`src/lib/matching.ts`). Sem expedição
   compatível: vai para "A conferir" da expedição mais próxima **a até 30 dias**; fora disso, viagem passada só
   informa e viagem futura fica "sem expedição". A escolha da Vay ("Mover") vale sobre a regra automática.
3. Abas da expedição: Passageiros / A conferir / Conferidos (SPEC 2.4). Negócio com vários passageiros precisa
   da aprovação da Vay, e a aprovação cai se a composição mudar.
4. Concluir uma expedição grava `finished_amount` e congela o valor; ela fica bloqueada enquanto houver negócio da
   agência em "A conferir". Reabrir descarta o valor. **O crédito em si é lançado manualmente pela equipe no HubSpot.**
5. Forma de pagamento: dinheiro gera cashback; 100% "Crédito na VAY" não gera; pagamento misto fica a definir (R$ 0).
6. Fuso de referência America/Sao_Paulo. Datas no banco em `date`/`timestamptz`; valores em `numeric(12,2)`.

## 7. Caminhos de integração com o sistema novo

Escolha conforme o sistema novo:

| Opção | Como | Prós / contras |
|---|---|---|
| **A. Manter como está e ligar por link/SSO** | O sistema novo abre o portal (subdomínio próprio). Para login único, os dois usam o mesmo Supabase Auth, ou o novo vira provedor OIDC | Menor esforço; as regras continuam testadas. Ficam dois sistemas no ar |
| **B. Ler o banco** | O sistema novo lê as tabelas do Supabase (Postgres direto ou API REST/PostgREST), com usuário próprio só de leitura ou com a sessão do usuário, para valer o RLS | Bom para relatórios e painéis. Não reimplementar o vínculo: ler `deals.matched_expedition_id`, `expedition_pending`, `finished_amount` |
| **C. Incorporar o código** | Copiar `src/lib/` (lógica pura, sem dependência de tela) para o sistema novo e reaproveitar `hubspot.ts`, `sync.ts`, `matching.ts`, `ledger.ts`, `commission.ts` | Uma base só. Levar os testes junto (`*.test.ts`, 123 testes) e manter as regras do `CLAUDE.md` |

Pontos de atenção:
- O **Ledger** (abas e totais) é calculado na hora, a partir de `deals` + `deal_passengers` + `expeditions` +
  `expedition_approvals` + `expedition_reviews`; ele **não fica gravado no banco**. Quem ler só o banco não tem as
  abas prontas: precisa usar `src/lib/ledger.ts` ou reimplementar com os testes.
- A lógica em `src/lib/*.ts` é TypeScript puro e testável. As telas ficam em `src/app/`.
- Se o novo sistema também sincronizar com o HubSpot, deixe **só um** sincronizador gravando em `deals`, para
  evitar que um apague o que o outro gravou.

## 8. Rodar localmente

```bash
npm install
cp .env.example .env.local   # preencher
npm run dev                  # http://localhost:3000
npm test                     # 123 testes; os de RLS precisam de Postgres local (PG_BIN ou TEST_DATABASE_URL)
npm run lint && npm run build
```

## 9. Exportar os dados atuais (se o sistema novo for herdar os dados)

Não há dado que exista só aqui, com exceção de: expedições, parceiros, usuários, aprovações, conferências,
escolhas "Mover", conclusões (`finished_amount`) e PDFs de acordo. Todo o resto é refeito pela sincronização.
Para levar esses dados:
- Supabase → Database → Backups (download), ou
  `pg_dump "<connection string do Supabase>" --data-only -n public > dados.sql`. A connection string fica em
  Project Settings → Database, e a senha é do banco.
- PDFs: Storage → bucket `anexos` → baixar a pasta `acordos/`.
- Usuários: Authentication → Users (as senhas não são exportáveis; no sistema novo, mandar um convite ou
  redefinir a senha).

## 10. Contas e acessos a transferir

- **GitHub:** acesso ao repositório `vayagora/vayagenciasparceiras`.
- **Vercel:** convidar para o time/projeto; o domínio e as variáveis de ambiente estão lá.
- **Supabase:** convidar para a organização/projeto (Settings → Team).
- **HubSpot:** o token é do app privado/Service Key criado pelo Caio; para o sistema novo, gerar um token
  próprio com os mesmos escopos de leitura.
- Nunca enviar chaves por chat ou e-mail: cadastrar direto nas variáveis de ambiente.
