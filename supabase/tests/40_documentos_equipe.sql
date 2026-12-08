-- Caminhos de arquivo nas RPCs da equipe (auditoria 2026-12-08, Etapa 3).
-- admin_registrar_documento só aceita arquivos que existem na pasta do
-- próprio aluno; admin_excluir_documento só devolve, para a Edge Function
-- apagar com service role, caminhos dessa pasta. Dados fictícios, tudo
-- dentro de uma transação desfeita no fim.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000004a1', 'admin40@exemplo.test'),
  ('00000000-0000-0000-0000-0000000004a2', 'recepcao40@exemplo.test');

insert into public.perfis (user_id, nome, perfil) values
  ('00000000-0000-0000-0000-0000000004a1', 'Admin Teste 40', 'Administrador'),
  ('00000000-0000-0000-0000-0000000004a2', 'Recepção Teste 40', 'Recepção');

insert into public.alunos (id, nome_completo, nascimento, idade, modalidade, whatsapp, cpf) values
  ('40000000-0000-0000-0000-000000000001', 'Aluno Ficticio Quarenta Um', '2012-01-01', 14, 'Natação', '000', '400.000.000-01'),
  ('40000000-0000-0000-0000-000000000002', 'Aluno Ficticio Quarenta Dois', '2012-02-02', 14, 'Natação', '000', '400.000.000-02');

insert into storage.objects (bucket_id, name) values
  ('documentos-aluno', '40000000-0000-0000-0000-000000000001/atestado-manual-1.pdf'),
  ('documentos-aluno', '40000000-0000-0000-0000-000000000002/atestado-manual-2.pdf');

-- Conteúdo já conferido pela Edge Function verificar-arquivo-documento
-- (auditoria 2026-12-08, Etapa 8): sem isto as RPCs recusam o caminho.
insert into public.arquivos_verificados (objeto_id, caminho, tipo)
select id, name, 'pdf' from storage.objects where bucket_id = 'documentos-aluno' and name like '40000000-%';

-- Documento antigo com caminho de outro aluno gravado (como era possível
-- antes desta correção): a exclusão não pode devolvê-lo.
insert into public.documentos_aluno (id, aluno_id, tipo, nome_arquivo, url, status) values
  ('40000000-0000-0000-0000-0000000000d1', '40000000-0000-0000-0000-000000000001', 'atestado',
   array['a.pdf', 'b.pdf', 'c.pdf'],
   array['40000000-0000-0000-0000-000000000001/atestado-manual-1.pdf',
         '40000000-0000-0000-0000-000000000002/atestado-manual-2.pdf',
         '40000000-0000-0000-0000-000000000001/../40000000-0000-0000-0000-000000000002/atestado-manual-2.pdf'],
   'pendente');

create function pg_temp.como40(p_uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end;
$$;

-- Recepção: caminhos inválidos são recusados com 22023.
select pg_temp.como40('00000000-0000-0000-0000-0000000004a2');
do $$
declare
  v_aluno uuid := '40000000-0000-0000-0000-000000000001';
  casos text[][] := array[
    array['caminho de outro aluno', '40000000-0000-0000-0000-000000000002/atestado-manual-2.pdf'],
    array['URL externa', 'https://exemplo.test/atestado.pdf'],
    array['caminho com ..', '40000000-0000-0000-0000-000000000001/../40000000-0000-0000-0000-000000000002/atestado-manual-2.pdf'],
    array['arquivo inexistente', '40000000-0000-0000-0000-000000000001/nao-existe.pdf']
  ];
  i int;
begin
  for i in 1 .. array_length(casos, 1) loop
    begin
      perform * from public.admin_registrar_documento(v_aluno, 'atestado', array['x.pdf'], array[casos[i][2]], current_date + 365);
      raise exception 'FALHA: recepção registrou %', casos[i][1];
    exception when invalid_parameter_value then null;
    end;
  end loop;

  begin
    perform * from public.admin_registrar_documento(v_aluno, 'atestado', array['x.pdf', 'y.pdf'],
      array['40000000-0000-0000-0000-000000000001/atestado-manual-1.pdf'], current_date + 365);
    raise exception 'FALHA: recepção registrou nomes e caminhos em quantidades diferentes';
  exception when invalid_parameter_value then null;
  end;

  begin
    perform * from public.admin_registrar_documento(v_aluno, 'atestado', array[repeat('n', 256)],
      array['40000000-0000-0000-0000-000000000001/atestado-manual-1.pdf'], current_date + 365);
    raise exception 'FALHA: recepção registrou nome de arquivo com mais de 255 caracteres';
  exception when invalid_parameter_value then null;
  end;

  -- Caminho válido continua funcionando.
  if (select count(*) from public.admin_registrar_documento(v_aluno, 'atestado', array['atestado.pdf'],
        array['40000000-0000-0000-0000-000000000001/atestado-manual-1.pdf'], current_date + 365)) <> 1 then
    raise exception 'FALHA: recepção não registrou documento válido';
  end if;
end $$;
reset role;

-- Administrador: a exclusão devolve só caminhos da pasta do aluno.
select pg_temp.como40('00000000-0000-0000-0000-0000000004a1');
do $$
declare
  v_urls text[];
begin
  select url into v_urls from public.admin_excluir_documento('40000000-0000-0000-0000-0000000000d1');
  if v_urls is distinct from array['40000000-0000-0000-0000-000000000001/atestado-manual-1.pdf'] then
    raise exception 'FALHA: admin_excluir_documento devolveu caminhos fora da pasta do aluno: %', v_urls;
  end if;
  if exists (select 1 from public.documentos_aluno where id = '40000000-0000-0000-0000-0000000000d1') then
    raise exception 'FALHA: documento não foi excluído';
  end if;
end $$;
reset role;

rollback;

select 'documentos_equipe: todos os testes passaram' as resultado;
