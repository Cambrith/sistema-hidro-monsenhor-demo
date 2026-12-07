-- Dados de DEMONSTRAÇÃO — 100% fictícios.
--
-- Nenhum nome, telefone, e-mail ou endereço abaixo pertence a uma pessoa
-- real. Use apenas na stack local (`supabase start` + `supabase db reset`);
-- nunca rode este arquivo num projeto de produção.
--
-- Contas da equipe (só existem na stack local, senha de demonstração):
--   usuário: administracao   senha: demo-1234   perfil: Administrador
--   usuário: recepcao        senha: demo-1234   perfil: Recepção
--   usuário: professor       senha: demo-1234   perfil: Professor
--
-- Aluno de demonstração para o Portal do Aluno:
--   nome: Ana Clara Exemplo   nascimento: 15/03/2015
--   3º fator (nome da mãe): Maria Exemplo

-- ------------------------------------------------------------------ turmas
insert into public.turmas (id, nome, modalidade, dia_semana, horario_inicio, horario_fim, professor, vagas_total, ativa) values
  ('10000000-0000-4000-8000-000000000001', 'Infantil A',       'Natação Infantil', 'Terças e quintas',  '08:00', '08:50', 'Prof. Demonstração', 12, true),
  ('10000000-0000-4000-8000-000000000002', 'Adulto Noite',     'Natação Adulta',   'Segundas e quartas', '19:00', '19:50', 'Prof. Demonstração', 15, true),
  ('10000000-0000-4000-8000-000000000003', 'Hidro Manhã',      'Hidroginástica',   'Segundas e sextas', '09:00', '09:50', 'Prof. Exemplo',      20, true),
  ('10000000-0000-4000-8000-000000000004', 'Infantil B (2025)', 'Natação Infantil', 'Sábados',           '10:00', '10:50', 'Prof. Exemplo',      10, false);

-- ------------------------------------------------------------------ alunos
insert into public.alunos (id, nome_completo, nascimento, idade, modalidade, turma, responsavel, telefone, whatsapp, email, observacoes, nome_mae, endereco, bairro, nivel, atestado_validade, parq_validade)
select v.id::uuid, v.nome, v.nasc::date,
       extract(year from age(current_date, v.nasc::date))::int,
       v.modalidade, v.turma, v.responsavel, null, v.whatsapp, v.email, v.obs,
       v.mae, v.endereco, 'Bairro Fictício', v.nivel,
       current_date + v.atestado_dias, current_date + v.parq_dias
from (values
  ('20000000-0000-4000-8000-000000000001', 'Ana Clara Exemplo',      '2015-03-15', 'Natação Infantil', 'Infantil A',   'Maria Exemplo',  '(24) 90000-0001', 'responsavel1@example.com', 'Aluna de demonstração do portal.', 'Maria Exemplo',  'Rua das Flores Fictícias, 100', 'iniciante',     180,  180),
  ('20000000-0000-4000-8000-000000000002', 'Bruno Teste da Silva',   '2013-07-02', 'Natação Infantil', 'Infantil A',   'Carla Teste',    '(24) 90000-0002', null,                       null,                               'Carla Teste',    null,                            'intermediario',  20,  200),
  ('20000000-0000-4000-8000-000000000003', 'Carlos Modelo Souza',    '1988-11-20', 'Natação Adulta',   'Adulto Noite', null,             '(24) 90000-0003', 'carlos.modelo@example.com', null,                              null,             'Av. Imaginária, 42',            'avancado',       -5,   90),
  ('20000000-0000-4000-8000-000000000004', 'Daniela Fictícia Rocha', '1992-01-08', 'Natação Adulta',   'Adulto Noite', null,             '(24) 90000-0004', null,                       null,                               null,             null,                            null,             60,   60),
  ('20000000-0000-4000-8000-000000000005', 'Elisa Amostra Lima',     '1956-05-30', 'Hidroginástica',   'Hidro Manhã',  null,             '(24) 90000-0005', null,                       'Prefere a raia próxima à escada.', 'Helena Amostra', null,                            null,            300,  300),
  ('20000000-0000-4000-8000-000000000006', 'Fernando Exemplar Dias', '1961-09-12', 'Hidroginástica',   'Hidro Manhã',  null,             '(24) 90000-0006', null,                       null,                               null,             'Travessa do Teste, 7',          null,             10,   10)
) as v(id, nome, nasc, modalidade, turma, responsavel, whatsapp, email, obs, mae, endereco, nivel, atestado_dias, parq_dias);

insert into public.alunos_turmas (aluno_id, turma_id) values
  ('20000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001'),
  ('20000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000001'),
  ('20000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000002'),
  ('20000000-0000-4000-8000-000000000004', '10000000-0000-4000-8000-000000000002'),
  ('20000000-0000-4000-8000-000000000005', '10000000-0000-4000-8000-000000000003'),
  ('20000000-0000-4000-8000-000000000006', '10000000-0000-4000-8000-000000000003');

-- ------------------------------------------------------- chamada e presença
insert into public.chamadas (id, turma_id, data, observacoes) values
  ('30000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', current_date - 2, 'Chamada de demonstração.');

insert into public.presencas (chamada_id, aluno_id, turma_id, data, status) values
  ('30000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', current_date - 2, 'presente'),
  ('30000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000001', current_date - 2, 'falta justificada');

-- ------------------------------------------------------------ lista de espera
insert into public.lista_espera (nome_aluno, nascimento, idade, modalidade, turno, horario_interesse, responsavel, whatsapp, observacoes, status)
select v.nome, v.nasc::date, extract(year from age(current_date, v.nasc::date))::int,
       v.modalidade, v.turno, v.horario, v.responsavel, v.whatsapp, v.obs, 'pendente'
from (values
  ('Gabriela Protótipo',  '2016-04-21', 'Natação Infantil', 'Manhã', 'Terça 08:00',   'Paula Protótipo', '(24) 90000-0011', 'Pré-cadastro de demonstração.'),
  ('Heitor Simulado',     '1979-12-03', 'Natação Adulta',   'Noite', 'Segunda 19:00', null,              '(24) 90000-0012', null),
  ('Irene Hipotética',    '1950-02-14', 'Hidroginástica',   'Manhã', null,            null,              '(24) 90000-0013', null)
) as v(nome, nasc, modalidade, turno, horario, responsavel, whatsapp, obs);

-- ------------------------------------------------------------------ avisos
insert into public.avisos (titulo, mensagem, resumo, importante, urgente, publico, visivel_portal, ativo) values
  ('Bem-vindo à demonstração',
   '<p>Este é um ambiente de <strong>demonstração</strong> com dados fictícios.</p><ul><li>Explore o painel</li><li>Teste o portal do aluno</li></ul>',
   'Ambiente com dados fictícios.', true, false, true, true, true),
  ('Piscina em manutenção (exemplo)',
   '<p>Aviso fictício: as aulas de sábado estão suspensas nesta semana.</p>',
   'Aulas de sábado suspensas.', false, true, true, true, true);

-- ------------------------------------------- contas da equipe (stack local)
-- Só roda quando existe o schema de Auth completo do Supabase local; no
-- Postgres de testes (scripts/testar-banco.sh) este bloco é ignorado.
do $$
declare
  conta record;
begin
  if to_regclass('auth.identities') is null then
    raise notice 'auth.identities ausente: contas de demonstração não criadas.';
    return;
  end if;

  for conta in
    select * from (values
      ('00000000-0000-4000-8000-0000000000a1'::uuid, 'administracao@demo.example.com', 'Administração (demo)', 'Administrador'),
      ('00000000-0000-4000-8000-0000000000a2'::uuid, 'recepcao@demo.example.com',      'Recepção (demo)',      'Recepção'),
      ('00000000-0000-4000-8000-0000000000a3'::uuid, 'professor@demo.example.com',     'Professor (demo)',     'Professor')
    ) as c(id, email, nome, perfil)
  loop
    insert into auth.users (
      instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, email_change, email_change_token_new, recovery_token
    ) values (
      '00000000-0000-0000-0000-000000000000', conta.id, 'authenticated', 'authenticated',
      conta.email, extensions.crypt('demo-1234', extensions.gen_salt('bf')), now(),
      '{"provider":"email","providers":["email"]}', jsonb_build_object('nome', conta.nome),
      now(), now(), '', '', '', ''
    );

    insert into auth.identities (
      id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at
    ) values (
      gen_random_uuid(), conta.id, conta.id::text,
      jsonb_build_object('sub', conta.id::text, 'email', conta.email, 'email_verified', true),
      'email', now(), now(), now()
    );

    insert into public.perfis (user_id, nome, perfil) values (conta.id, conta.nome, conta.perfil);
  end loop;
end
$$;
