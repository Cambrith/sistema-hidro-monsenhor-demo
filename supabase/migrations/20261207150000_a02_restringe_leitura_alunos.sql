-- Auditoria de segurança 2026-12-07 — A-02 (parte 2).
--
-- Leitura direta de `alunos` e da lista de espera passa a ser só de
-- Administrador e Recepção. O Professor usa equipe_alunos_da_turma()
-- (criada em 20261207140100) na tela de chamada.

alter policy "alunos leitura equipe" on public.alunos
  using (meu_perfil() = any (array['Administrador', 'Recepção']));

alter policy "pre_cadastros leitura equipe" on public.lista_espera
  using (meu_perfil() = any (array['Administrador', 'Recepção']));
