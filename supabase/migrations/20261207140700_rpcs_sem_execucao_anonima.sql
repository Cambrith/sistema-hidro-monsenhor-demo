-- Auditoria de segurança 2026-12-07 — defesa em profundidade.
--
-- Funções novas em public recebem EXECUTE para PUBLIC/anon por padrão.
-- Todas as RPCs admin_*, diagnostico_*, portal_* e equipe_* já checam
-- perfil/posse por dentro, mas não há motivo para um visitante sem login
-- conseguir chamá-las. As funções usadas dentro de policies (meu_perfil,
-- eh_admin, eh_recepcao, eh_professor, meu_aluno_id) continuam executáveis
-- por anon: a leitura pública de avisos avalia essas policies.
do $$
declare
  f record;
begin
  for f in
    select p.oid::regprocedure as assinatura
    from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.prokind = 'f'
      and (p.proname like 'admin\_%' or p.proname like 'diagnostico\_%'
           or p.proname like 'portal\_%' or p.proname like 'equipe\_%'
           or p.proname = 'aluno_uploads_ultimas_24h')
  loop
    execute format('revoke execute on function %s from public, anon', f.assinatura);
    execute format('grant execute on function %s to authenticated, service_role', f.assinatura);
  end loop;
end;
$$;
