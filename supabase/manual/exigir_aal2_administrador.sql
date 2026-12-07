-- [A-03] Exigir verificação em duas etapas (TOTP, nível aal2) do perfil
-- Administrador no BANCO, não só na tela de login.
--
-- NÃO é uma migração automática: fica fora de supabase/migrations de
-- propósito. Aplicar só depois que TODA conta com perfil Administrador:
--   1. tiver pareado o app autenticador em Segurança e Acessos >
--      "Verificação em duas etapas"; e
--   2. tiver saído e entrado de novo usando o código (sessão aal2).
-- Aplicar antes disso deixa o Administrador sem acesso aos dados (o painel
-- abre, mas toda consulta volta vazia ou "Acesso negado").
--
-- Como funciona: meu_perfil() e admin_perfil_atual() são a base de todas as
-- policies e RPCs de equipe. Para Administrador, elas passam a devolver NULL
-- quando o token não é aal2 -- um Administrador logado só com senha (ou uma
-- senha vazada usada direto na API) fica sem nenhum privilégio. Recepção e
-- Professor não mudam.
--
-- Teste local: supabase/tests/20_mfa_manual.sql (scripts/testar-banco.sh).
--
-- Desfazer (volta ao comportamento atual):
--   create or replace function public.meu_perfil() returns text
--   language sql stable security definer set search_path to 'public' as $$
--     select perfil from public.perfis where user_id = auth.uid() and ativo = true limit 1;
--   $$;
--   create or replace function public.admin_perfil_atual() returns text
--   language sql stable security definer set search_path to 'public' as $$
--     select perfil from perfis where user_id = auth.uid() and ativo = true limit 1;
--   $$;

create or replace function public.meu_perfil() returns text
language sql stable security definer set search_path to 'public' as $$
  select case
           when p.perfil = 'Administrador'
                and coalesce(auth.jwt() ->> 'aal', 'aal1') <> 'aal2' then null
           else p.perfil
         end
  from public.perfis p
  where p.user_id = auth.uid() and p.ativo = true
  limit 1;
$$;

create or replace function public.admin_perfil_atual() returns text
language sql stable security definer set search_path to 'public' as $$
  select public.meu_perfil();
$$;
