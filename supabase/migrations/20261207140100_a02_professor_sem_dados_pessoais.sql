-- Auditoria de segurança 2026-12-07 — A-02.
--
-- O Professor lia todas as colunas de todos os alunos (CPF, nome da mãe,
-- endereço, nascimento, telefone) direto pela API. Nome da mãe/endereço +
-- nome + nascimento são exatamente os fatores do login do portal do aluno.
-- Esta migração cria a função que a tela de chamada passa a usar (só id,
-- nome e idade). A troca das policies fica na migração
-- 20261207150000_a02_restringe_leitura_alunos.sql, aplicada junto com o
-- deploy do front-end que usa esta função.

create or replace function public.equipe_alunos_da_turma(p_turma_id uuid)
returns table (id uuid, nome_completo text, idade integer)
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
begin
  if coalesce(meu_perfil(), '') not in ('Administrador', 'Recepção', 'Professor') then
    raise exception 'Acesso negado.' using errcode = '42501';
  end if;

  return query
  select a.id,
         a.nome_completo,
         date_part('year', age((now() at time zone 'America/Sao_Paulo')::date, a.nascimento))::int
  from alunos_turmas at
  join alunos a on a.id = at.aluno_id
  where at.turma_id = p_turma_id
    and at.ativo = true
    and a.ativo = true
  order by a.nome_completo;
end;
$function$;

revoke execute on function public.equipe_alunos_da_turma(uuid) from public, anon;
grant execute on function public.equipe_alunos_da_turma(uuid) to authenticated;
