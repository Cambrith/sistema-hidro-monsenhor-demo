-- Limites de tamanho nas colunas de texto (auditoria 2026-12-08, Etapa 7,
-- item 6).
--
-- Nenhuma coluna text/text[] de public tinha limite: uma RPC ou tela que
-- esquecesse de validar aceitava textos de megabytes. Os limites abaixo ficam
-- bem acima do maior valor real medido em produção (só consultas agregadas:
-- MAX(char_length), COUNT) e do que as telas aceitam. Ex.: maior
-- observação de aluno 506 → limite 5000; maior aviso 624 → 20000.
--
-- Cada CHECK entra NOT VALID (sem varrer a tabela com trava) e em seguida
-- passa por VALIDATE CONSTRAINT, que confere os dados existentes.

do $$
declare
  -- tabela, coluna, limite
  limites text[][] := array[
    array['alunos', 'nome_completo', '200'],
    array['alunos', 'nome_mae', '200'],
    array['alunos', 'nome_pai', '200'],
    array['alunos', 'responsavel', '200'],
    array['alunos', 'endereco', '300'],
    array['alunos', 'bairro', '120'],
    array['alunos', 'complemento', '200'],
    array['alunos', 'cep', '20'],
    array['alunos', 'cpf', '20'],
    array['alunos', 'email', '254'],
    array['alunos', 'telefone', '30'],
    array['alunos', 'telefone_fixo', '30'],
    array['alunos', 'whatsapp', '30'],
    array['alunos', 'modalidade', '100'],
    array['alunos', 'nivel', '100'],
    array['alunos', 'turma', '100'],
    array['alunos', 'observacoes', '5000'],
    array['avisos', 'titulo', '200'],
    array['avisos', 'resumo', '500'],
    array['avisos', 'mensagem', '20000'],
    array['backups_log', 'gerado_por', '254'],
    array['backups_log', 'tipo', '50'],
    array['chamadas', 'observacoes', '2000'],
    array['documentos_aluno', 'tipo', '50'],
    array['documentos_aluno', 'status', '50'],
    array['documentos_aluno', 'observacao', '1000'],
    array['lista_espera', 'nome_aluno', '200'],
    array['lista_espera', 'responsavel', '200'],
    array['lista_espera', 'email', '254'],
    array['lista_espera', 'telefone', '30'],
    array['lista_espera', 'whatsapp', '30'],
    array['lista_espera', 'modalidade', '100'],
    array['lista_espera', 'turno', '50'],
    array['lista_espera', 'horario_interesse', '200'],
    array['lista_espera', 'escola_turma', '200'],
    array['lista_espera', 'status', '50'],
    array['lista_espera', 'observacoes', '2000'],
    array['ocorrencias_alunos', 'tipo', '100'],
    array['ocorrencias_alunos', 'titulo', '200'],
    array['ocorrencias_alunos', 'descricao', '5000'],
    array['ocorrencias_alunos', 'registrado_por', '200'],
    array['perfis', 'nome', '200'],
    array['perfis', 'perfil', '50'],
    array['presencas', 'status', '50'],
    array['presencas', 'observacao', '1000'],
    array['push_subscriptions', 'endpoint', '1000'],
    array['push_subscriptions', 'p256dh', '200'],
    array['push_subscriptions', 'auth_key', '100'],
    array['tentativas_login_aluno', 'chave', '128'],
    array['turmas', 'nome', '200'],
    array['turmas', 'modalidade', '100'],
    array['turmas', 'dia_semana', '100'],
    array['turmas', 'professor', '200']
  ];
  -- Arrays: tabela, coluna, máximo de itens, máximo de caracteres somados
  listas text[][] := array[
    array['backups_log', 'tabelas', '50', '5000'],
    array['documentos_aluno', 'nome_arquivo', '10', '2550'],
    array['documentos_aluno', 'url', '10', '5000']
  ];
  i int;
  nome text;
begin
  for i in 1 .. array_length(limites, 1) loop
    nome := limites[i][1] || '_' || limites[i][2] || '_tamanho';
    execute format('alter table public.%I add constraint %I check (char_length(%I) <= %s) not valid',
                   limites[i][1], nome, limites[i][2], limites[i][3]);
    execute format('alter table public.%I validate constraint %I', limites[i][1], nome);
  end loop;

  for i in 1 .. array_length(listas, 1) loop
    nome := listas[i][1] || '_' || listas[i][2] || '_tamanho';
    execute format('alter table public.%I add constraint %I check (cardinality(%I) <= %s and char_length(array_to_string(%I, '''')) <= %s) not valid',
                   listas[i][1], nome, listas[i][2], listas[i][3], listas[i][2], listas[i][4]);
    execute format('alter table public.%I validate constraint %I', listas[i][1], nome);
  end loop;
end $$;
