-- Auditoria de segurança 2026-12-07 — B-03.
--
-- O portal lia o aluno_id de user_metadata, que o próprio usuário pode
-- alterar com supabase.auth.updateUser(). O banco sempre decidiu pelo
-- vínculo alunos.auth_user_id (correto), então o impacto era só na tela.
-- Copia o aluno_id para app_metadata (só o servidor escreve), a partir do
-- vínculo real; a Edge Function garantir-usuario-aluno passa a manter isso.

update auth.users u
set raw_app_meta_data = coalesce(u.raw_app_meta_data, '{}'::jsonb) || jsonb_build_object('aluno_id', a.id::text)
from public.alunos a
where a.auth_user_id = u.id
  and coalesce(u.raw_app_meta_data ->> 'aluno_id', '') <> a.id::text;
