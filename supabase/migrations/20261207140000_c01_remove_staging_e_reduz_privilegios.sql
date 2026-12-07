-- Auditoria de segurança 2026-12-07 — C-01 e privilégios da API.
--
-- 1) _staging_cadastro_check (nome + nascimento de alunos do sistema
--    legado) foi criada em 20260716234733 sem RLS. No banco real ela já
--    não existe (removida pelo painel); este drop deixa isso registrado e
--    garante o mesmo resultado em qualquer banco recriado pelas migrações.
drop table if exists public._staging_cadastro_check;

-- 2) TRUNCATE ignora RLS. Os papéis da API (anon/authenticated) recebiam
--    ALL nas tabelas por causa dos privilégios padrão antigos do Supabase.
--    Nenhum fluxo do app usa TRUNCATE, TRIGGER ou REFERENCES.
revoke truncate, trigger, references on all tables in schema public from anon, authenticated;
