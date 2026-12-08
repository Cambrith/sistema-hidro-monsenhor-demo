# Sistema Hidro e Natação Monsenhor — versão de demonstração

Sistema web de gestão para um centro público de natação e hidroginástica em
Pedro do Rio, Petrópolis (RJ). Ele tem três partes:

- **site institucional** para a comunidade;
- **Portal do Aluno**, onde o aluno vê presenças, avisos e documentos;
- **painel interno** para a recepção, os professores e a administração.

Este repositório é a **versão de portfólio**. Ela não aponta para nenhum
ambiente real e traz só **dados fictícios**. O sistema em produção fica num
repositório privado.

**Demonstração ao vivo:** https://sistema-hidro-monsenhor-demo.vercel.app
(banco Supabase próprio, só com os dados fictícios de `supabase/seed.demo.sql`;
os acessos de teste estão na tabela abaixo).

## Funcionalidades

**Site público**
- Página institucional com as modalidades (natação infantil, natação adulta e hidroginástica).
- Pré-inscrição para a lista de espera, mural de avisos e página de acesso rápido.

**Portal do Aluno**
- Login sem senha. O aluno informa:
  - o nome;
  - a data de nascimento;
  - um terceiro fator (nome da mãe ou endereço).
- Há limite de tentativas por aluno e por IP.
- Presenças, avisos (com notificações push via Web Push/PWA) e dados cadastrais.
- Envio de atestado médico e PAR-Q, com controle de validade.

**Painel interno** (perfis Administrador, Recepção e Professor)
- Alunos, turmas, chamada e presença, lista de espera e pré-cadastros.
- Editor de avisos com HTML sanitizado e conferência de documentos.
- Relatórios com exportação em PDF e CSV.
- Diagnóstico do ambiente, backup e indicadores de segurança.
- Suporte a MFA (TOTP) para administradores.
- Sessão com duração máxima e logout por inatividade.
- Opção "computador compartilhado", que guarda a sessão só até fechar o navegador.

## Arquitetura e tecnologias

| Camada | Tecnologia |
| --- | --- |
| Front-end | React 19, TanStack Start/Router (modo SPA), Vite 7, Tailwind CSS 4, shadcn/ui |
| Back-end | Supabase: Postgres com Row Level Security, Auth, Storage, Edge Functions (Deno) |
| Hospedagem | Firebase Hosting, com cabeçalhos de segurança e CSP |
| Qualidade | Vitest + jsdom, testes de RLS em Postgres local, GitHub Actions |

### Decisões de segurança
- **Row Level Security em todas as tabelas.** As permissões saem do perfil do
  usuário logado (`meu_perfil()`). O professor vê só nome e idade dos alunos
  das turmas dele, por uma RPC dedicada.
- **Funções `SECURITY DEFINER` revisadas**, sem execução por usuário anônimo.
- **Edge Functions com CORS restrito.** Elas validam os parâmetros (UUIDs,
  caminhos de arquivo) e limitam tentativas de login por aluno e por IP com
  chaves HMAC.
- **Avisos em HTML sanitizados com DOMPurify** (lista branca de tags, sem
  atributos), com testes contra payloads de XSS conhecidos.
- **Storage com limite de tamanho e de tipo de arquivo.** O aluno só envia e
  cancela os próprios documentos.
- **MFA preparado.** O script `supabase/manual/exigir_aal2_administrador.sql`
  exige `aal2` para administradores depois que o TOTP estiver pareado.

## Como rodar localmente

Pré-requisitos: Node 22+, [Supabase CLI](https://supabase.com/docs/guides/local-development) e Docker.

```bash
npm install
supabase start          # sobe Postgres, Auth, Storage e Edge Functions locais
supabase db reset       # aplica as migrações e o seed fictício (supabase/seed.demo.sql)
cp .env.example .env.local
# preencha VITE_SUPABASE_URL e VITE_SUPABASE_ANON_KEY com os valores do `supabase status`
supabase functions serve   # em outro terminal, para o login do Portal do Aluno
npm run dev
```

### Acessos de demonstração (stack local e demonstração ao vivo)

| Onde | Usuário | Senha / dados |
| --- | --- | --- |
| Painel | `administracao` | `demo-1234` |
| Painel | `recepcao` | `demo-1234` |
| Painel | `professor` | `demo-1234` |
| Portal do Aluno | Ana Clara Exemplo | nascimento 15/03/2015, nome da mãe "Maria Exemplo" |

Todos os nomes, telefones e endereços do seed são inventados.

## Testes

```bash
npm test                    # testes unitários (sanitização de avisos, sessão, MFA)
scripts/testar-banco.sh     # migrações + testes de RLS num Postgres local (sem Docker)
npm run build
```

## Estrutura

```
src/rotas/            páginas (site público, portal.*, painel.*)
src/componentes/      componentes de interface
src/utilitarios/      autenticação, Supabase, sanitização, exportação
supabase/migrations/  esquema do banco, RLS e RPCs
supabase/functions/   Edge Functions (Deno)
supabase/tests/       testes de controle de acesso
supabase/seed.demo.sql  dados fictícios da demonstração
```

## Equipe A.T.L.A.S.

Projeto desenvolvido pela equipe **A.T.L.A.S.**:

- Enzo Campbell
- Gabriel Martins
- João Vitor Ramos
- Lucas Ribeiro
- Miguel Rodrigues
