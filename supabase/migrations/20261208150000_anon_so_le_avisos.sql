-- anon só lê avisos (auditoria 2026-12-08, Etapa 5).
--
-- O padrão do Supabase dá ao anon todos os privilégios em toda tabela de
-- public, e só o RLS segurava o acesso. Uma política futura escrita "to
-- public" sem checar o perfil abriria escrita para quem não está logado.
-- O site público só lê avisos; o resto do acesso de anon passa por funções
-- SECURITY DEFINER (eh_admin, meu_perfil...), que não dependem disto.

revoke all on all tables in schema public from anon;
grant select on public.avisos to anon;

-- Tabelas criadas depois (pelo dono das migrações) também nascem sem anon.
alter default privileges in schema public revoke all on tables from anon;
