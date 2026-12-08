# Sistema Hidro Monsenhor — Gestão Esportiva & Portal do Aluno

> Sistema web de gestão para um centro municipal de natação e hidroginástica:
> turmas, matrículas, lista de espera, chamada de presença, validação de
> documentos médicos e um portal do aluno, com segurança aplicada no próprio
> banco de dados.

[![License: Apache 2.0](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](./LICENSE)
[![React](https://img.shields.io/badge/React-19-61DAFB?logo=react&logoColor=white)](https://react.dev)
[![TypeScript](https://img.shields.io/badge/TypeScript-5-3178C6?logo=typescript&logoColor=white)](https://www.typescriptlang.org)
[![Supabase](https://img.shields.io/badge/Supabase-Auth%20%C2%B7%20Storage%20%C2%B7%20Edge-3FCF8E?logo=supabase&logoColor=white)](https://supabase.com)
[![PostgreSQL RLS](https://img.shields.io/badge/PostgreSQL-Row_Level_Security-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org/docs/current/ddl-rowsecurity.html)
[![CI](https://github.com/Cambrith/sistema-hidro-monsenhor-demo/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Cambrith/sistema-hidro-monsenhor-demo/actions/workflows/ci.yml)

**[▶ Abrir a demonstração ao vivo](https://sistema-hidro-monsenhor-demo.vercel.app)**

Este repositório é a **versão de portfólio** de um sistema em uso real num
centro público de natação e hidroginástica em Pedro do Rio, Petrópolis (RJ).
Ele não aponta para nenhum ambiente real e traz **apenas dados fictícios**; o
sistema em produção fica num repositório privado.

## Sumário

- [Demonstração ao vivo e credenciais de teste](#demonstração-ao-vivo-e-credenciais-de-teste)
- [Visão geral e funcionalidades por perfil](#visão-geral-e-funcionalidades-por-perfil)
- [Arquitetura e stack tecnológica](#arquitetura-e-stack-tecnológica)
- [Engenharia de segurança e conformidade (LGPD)](#engenharia-de-segurança-e-conformidade-lgpd)
- [Estrutura do projeto](#estrutura-do-projeto)
- [Como executar localmente](#como-executar-localmente)
- [Autoria e licença](#autoria-e-licença)

## Demonstração ao vivo e credenciais de teste

A demonstração em <https://sistema-hidro-monsenhor-demo.vercel.app> roda sobre
um projeto Supabase **isolado**, populado só com os dados de
[`supabase/seed.demo.sql`](./supabase/seed.demo.sql). Todos os nomes,
telefones, e-mails e endereços são inventados.

| Perfil | Rota de acesso | Credenciais / como testar | Permissões no sistema |
| --- | --- | --- | --- |
| Administrador | [`/painel/login`](https://sistema-hidro-monsenhor-demo.vercel.app/painel/login) | usuário `administracao` (`administracao@demo.example.com`) · senha `demo-1234` | Acesso total: usuários, turmas, alunos, relatórios, diagnóstico, backup e segurança |
| Recepção | [`/painel/login`](https://sistema-hidro-monsenhor-demo.vercel.app/painel/login) | usuário `recepcao` (`recepcao@demo.example.com`) · senha `demo-1234` | Atendimento e gestão do dia a dia: alunos, pré-cadastros, lista de espera, documentos e avisos |
| Professor | [`/painel/login`](https://sistema-hidro-monsenhor-demo.vercel.app/painel/login) | usuário `professor` (`professor@demo.example.com`) · senha `demo-1234` | Chamada das próprias turmas; vê só nome e idade dos alunos delas |
| Aluno | [`/portal`](https://sistema-hidro-monsenhor-demo.vercel.app/portal) | nome **Ana Clara Exemplo** · nascimento **15/03/2015** · 3º fator (nome da mãe) **Maria Exemplo** | Apenas os próprios dados, presenças, avisos e documentos |

> [!NOTE]
> O plano gratuito do Supabase pausa o projeto após 7 dias sem uso. Se o
> primeiro acesso demorar ou falhar, aguarde alguns instantes e tente de novo.

## Visão geral e funcionalidades por perfil

### Site público — `/`, `/avisos`, `/inscricao`

- Página institucional com as modalidades (natação infantil, natação adulta e hidroginástica).
- Mural de avisos públicos.
- Pré-inscrição para a lista de espera e página de acesso rápido (`/acesso-rapido`).

### Portal do Aluno — `/portal`

- **Login sem senha tradicional** em duas etapas: o aluno informa nome e data
  de nascimento; o servidor então pede um terceiro fator (nome da mãe ou
  endereço) para confirmar a identidade.
- Turmas, horários e histórico de presenças.
- Avisos internos, com notificações push (Web Push / PWA instalável).
- Envio e acompanhamento de **atestado médico** e **questionário PAR-Q**, com controle de validade.
- Consulta dos dados cadastrais.

### Painel administrativo — `/painel`

Controle por perfil (**Administrador**, **Recepção**, **Professor**):

- Gestão de alunos, turmas, pré-cadastros e lista de espera.
- Registro de chamada e presença.
- Conferência e aprovação de documentos (atestados e PAR-Q).
- Editor de avisos com HTML sanitizado e envio de notificações push.
- Relatórios com exportação em PDF e CSV.
- Diagnóstico do ambiente, backup e indicadores de segurança.
- MFA (TOTP) para administradores, sessão com duração máxima, logout por
  inatividade e modo "computador compartilhado".

## Arquitetura e stack tecnológica

```mermaid
flowchart LR
    U([Usuário]) --> SPA["React SPA<br/>TanStack Router"]
    SPA -. servida por .-> V["Vercel<br/>cabeçalhos de segurança"]
    SPA -->|login da equipe| AUTH["Supabase Auth<br/>senha + MFA TOTP"]
    SPA -->|consultas com JWT| DB[("PostgreSQL<br/>Row Level Security")]
    SPA -->|URLs assinadas| ST[["Storage privado<br/>documentos-aluno"]]
    SPA -->|login do aluno, push,<br/>exclusões| EF["Edge Functions<br/>Deno"]
    EF -->|service role| DB
    EF --> AUTH
    EF --> ST
    AUTH -. auth.uid() .-> DB
```

| Camada | Tecnologias | Por quê |
| --- | --- | --- |
| Front-end | React 19, TypeScript 5, Vite 7 | Tipagem ponta a ponta e build rápido |
| Roteamento e estado | TanStack Start/Router (modo SPA), TanStack Query | Rotas por arquivo com tipos gerados; cache e revalidação de dados do servidor |
| Estilização e UI | Tailwind CSS 4, shadcn/ui (Radix), lucide-react | Componentes acessíveis e consistentes sem CSS sob medida |
| Back-end e banco | Supabase: PostgreSQL 17 com RLS, Auth, Storage | A regra de acesso fica no banco, não só no front-end |
| Serverless | Supabase Edge Functions (Deno) | Operações que exigem service role ficam fora do navegador |
| Qualidade e CI | Vitest + jsdom, testes SQL de RLS, ESLint, Prettier, GitHub Actions | Cada PR roda testes, build e as regras de acesso do banco |

## Engenharia de segurança e conformidade (LGPD)

O sistema guarda dados de menores e documentos de saúde, então a proteção foi
desenhada em camadas:

- **Row Level Security em todas as tabelas.** As permissões derivam do perfil
  do usuário autenticado (`auth.uid()` → `meu_perfil()`). O aluno só enxerga o
  próprio registro (sem IDOR entre alunos), e o professor vê apenas nome e
  idade dos alunos das turmas dele, por uma RPC dedicada; CPF, nome da mãe,
  telefone e endereço ficam fora do alcance desses perfis. Funções `SECURITY DEFINER`
  foram revisadas e não executam para usuários anônimos.
- **Login do aluno em múltiplos fatores, com anti-força bruta.** A Edge
  Function `garantir-usuario-aluno` faz o fluxo `identificar → verificar`
  (nome + nascimento, depois o 3º fator). Tentativas são contadas por aluno e
  por IP, com chaves **HMAC-SHA-256** derivadas de um segredo do servidor, e
  geram bloqueio temporário ao atingir o limite.
- **Documentos sensíveis em bucket privado.** Atestados e PAR-Q ficam no bucket
  `documentos-aluno`, com limite de tamanho e de tipo de arquivo, e só são
  abertos por **URLs assinadas de curta duração** (10 minutos). O aluno só
  envia e cancela os próprios documentos.
- **Prevenção de XSS e cabeçalhos HTTP.** Os avisos em HTML passam por
  `DOMPurify` com lista branca mínima de tags (`p`, `strong`, `em`, `ul`,
  `li`…) e **nenhum atributo**, com testes contra payloads conhecidos. A
  hospedagem envia `X-Frame-Options: DENY`, `X-Content-Type-Options: nosniff`,
  `Referrer-Policy`, `Permissions-Policy`, `Cross-Origin-Opener-Policy`,
  `Strict-Transport-Security` e uma `Content-Security-Policy` (na
  demonstração, em modo *Report-Only*).
- **Testes de segurança no CI.** O workflow [`ci.yml`](./.github/workflows/ci.yml)
  roda a cada push na `main` e em todo Pull Request: `npm test` (sanitização,
  sessão, MFA), `npm run build` e
  [`scripts/testar-banco.sh`](./scripts/testar-banco.sh), que aplica todas as
  migrações num PostgreSQL limpo e executa os testes de regressão de RLS de
  [`supabase/tests/`](./supabase/tests).
- **MFA preparado para administradores.** O script
  [`supabase/manual/exigir_aal2_administrador.sql`](./supabase/manual/exigir_aal2_administrador.sql)
  passa a exigir `aal2` depois que o TOTP estiver pareado.

## Estrutura do projeto

```text
.
├── src/
│   ├── rotas/            # páginas: site público, portal.* e painel.*
│   ├── componentes/      # componentes de interface (ui/ = shadcn)
│   ├── hooks/            # hooks React compartilhados
│   └── utilitarios/      # autenticação, cliente Supabase, sanitização, exportação, PWA
├── supabase/
│   ├── migrations/       # esquema do banco, políticas RLS e RPCs
│   ├── functions/        # Edge Functions (Deno)
│   ├── tests/            # testes SQL de controle de acesso
│   ├── manual/           # scripts aplicados à mão (ex.: exigir MFA)
│   └── seed.demo.sql     # dados fictícios da demonstração
├── scripts/
│   └── testar-banco.sh   # migrações + testes de RLS num Postgres temporário
├── public/               # ícones, manifest e service worker
└── .github/workflows/    # CI (testes, build e banco)
```

## Como executar localmente

### Pré-requisitos

- [Node.js](https://nodejs.org) 22+ e npm
- [Supabase CLI](https://supabase.com/docs/guides/local-development) e Docker (stack local)
- PostgreSQL 15+ (`initdb`, `pg_ctl`, `psql`) para `scripts/testar-banco.sh`

### Passo a passo

1. Clone o repositório e instale as dependências:

   ```bash
   git clone https://github.com/Cambrith/sistema-hidro-monsenhor-demo.git
   ```

   ```bash
   cd sistema-hidro-monsenhor-demo && npm install
   ```

2. Suba a stack local do Supabase e aplique as migrações com o seed fictício:

   ```bash
   supabase start
   ```

   ```bash
   supabase db reset
   ```

   O `db reset` aplica `supabase/migrations/` e carrega `supabase/seed.demo.sql`.

3. Configure as variáveis de ambiente a partir do modelo:

   ```bash
   cp .env.example .env.local
   ```

   Preencha `VITE_SUPABASE_URL` e `VITE_SUPABASE_ANON_KEY` com os valores
   mostrados por `supabase status`.

4. Em outro terminal, sirva as Edge Functions (necessárias para o login do Portal do Aluno):

   ```bash
   supabase functions serve
   ```

5. Rode os testes:

   ```bash
   npm test
   ```

   ```bash
   scripts/testar-banco.sh
   ```

6. Inicie o servidor de desenvolvimento:

   ```bash
   npm run dev
   ```

Use as mesmas [credenciais de teste](#demonstração-ao-vivo-e-credenciais-de-teste)
da demonstração ao vivo.

## Autoria e licença

Desenvolvido por **Enzo Campbell** ([@Cambrith](https://github.com/Cambrith)).

Distribuído sob a **Apache License 2.0**. Veja o arquivo [`LICENSE`](./LICENSE).

### Agradecimentos

À equipe **A.T.L.A.S.** (Curso Técnico em Informática — Liceu São José de
Itaipava), pela colaboração no levantamento de requisitos e nos testes
funcionais.
