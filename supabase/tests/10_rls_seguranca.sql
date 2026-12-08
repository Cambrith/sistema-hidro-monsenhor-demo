-- Testes de controle de acesso (auditoria de segurança 2026-12-07).
-- Roda no banco local criado por scripts/testar-banco.sh, depois de todas
-- as migrações. Todos os dados são fictícios. Cada bloco falha com
-- `raise exception` se a regra de segurança não se comportar como esperado.

\set ON_ERROR_STOP on

-- ------------------------------------------------------------ dados fake
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin@exemplo.test'),
  ('00000000-0000-0000-0000-0000000000a2', 'recepcao@exemplo.test'),
  ('00000000-0000-0000-0000-0000000000a3', 'professor@exemplo.test'),
  ('00000000-0000-0000-0000-0000000000b1', 'aluno1@alunos.exemplo.test'),
  ('00000000-0000-0000-0000-0000000000b2', 'aluno2@alunos.exemplo.test'),
  ('00000000-0000-0000-0000-0000000000c1', 'intruso@exemplo.test');

insert into public.perfis (user_id, nome, perfil) values
  ('00000000-0000-0000-0000-0000000000a1', 'Admin Teste', 'Administrador'),
  ('00000000-0000-0000-0000-0000000000a2', 'Recepção Teste', 'Recepção'),
  ('00000000-0000-0000-0000-0000000000a3', 'Professor Teste', 'Professor');

insert into public.alunos (id, nome_completo, nascimento, idade, modalidade, whatsapp, cpf, nome_mae, endereco, auth_user_id) values
  ('10000000-0000-0000-0000-000000000001', 'Aluno Ficticio Um', '2010-01-01', 16, 'Natação', '000', '000.000.000-00', 'Mae Ficticia Um', 'Rua Ficticia 1', '00000000-0000-0000-0000-0000000000b1'),
  ('10000000-0000-0000-0000-000000000002', 'Aluno Ficticio Dois', '2011-02-02', 15, 'Natação', '000', '111.111.111-11', 'Mae Ficticia Dois', 'Rua Ficticia 2', '00000000-0000-0000-0000-0000000000b2');

insert into public.turmas (id, nome, modalidade) values ('20000000-0000-0000-0000-000000000001', 'Turma Teste', 'Natação');
insert into public.alunos_turmas (aluno_id, turma_id) values
  ('10000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001'),
  ('10000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001');

insert into public.lista_espera (nome_aluno, nascimento, idade, modalidade, turno, whatsapp)
values ('Pessoa Ficticia', '2015-05-05', 11, 'Natação', 'Manhã', '000');

insert into public.avisos (titulo, mensagem, publico, ativo) values ('Aviso público', 'texto', true, true);

insert into storage.objects (bucket_id, name) values
  ('documentos-aluno', '10000000-0000-0000-0000-000000000001/atestado-1.pdf'),
  ('documentos-aluno', '10000000-0000-0000-0000-000000000002/atestado-2.pdf');

-- Conteúdo já conferido pela Edge Function verificar-arquivo-documento
-- (auditoria 2026-12-08, Etapa 8): sem isto as RPCs recusam o caminho.
insert into public.arquivos_verificados (objeto_id, caminho, tipo)
select id, name, 'pdf' from storage.objects where bucket_id = 'documentos-aluno' and name like '10000000-%';

-- Helper: entra como um usuário (ou anon) dentro da transação atual.
create function pg_temp.como(p_uid text) returns void language plpgsql as $$
begin
  if p_uid is null then
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    execute 'set local role anon';
  else
    perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
    execute 'set local role authenticated';
  end if;
end;
$$;

-- ------------------------------------------------------------ anon
begin;
select pg_temp.como(null);
do $$ begin
  begin
    perform count(*) from public.alunos;
    raise exception 'FALHA: anon lê alunos';
  exception when insufficient_privilege then null;
  end;
  begin
    perform count(*) from public.perfis;
    raise exception 'FALHA: anon lê perfis';
  exception when insufficient_privilege then null;
  end;
  if (select count(*) from public.avisos) <> 1 then raise exception 'FALHA: anon não lê aviso público'; end if;
  begin
    perform public.admin_listar_documentos();
    raise exception 'FALHA: anon executa admin_listar_documentos';
  exception when insufficient_privilege then null;
  end;
  begin
    perform * from public.portal_meus_dados('10000000-0000-0000-0000-000000000001');
    raise exception 'FALHA: anon executa portal_meus_dados';
  exception when insufficient_privilege then null;
  end;
end $$;
rollback;

-- ------------------------------------------------------------ professor (A-02)
begin;
select pg_temp.como('00000000-0000-0000-0000-0000000000a3');
do $$
declare r record;
begin
  if (select count(*) from public.alunos) <> 0 then raise exception 'FALHA: professor lê tabela alunos'; end if;
  if (select count(*) from public.lista_espera) <> 0 then raise exception 'FALHA: professor lê lista de espera'; end if;
  if (select count(*) from public.equipe_alunos_da_turma('20000000-0000-0000-0000-000000000001')) <> 2 then
    raise exception 'FALHA: professor não lista alunos da turma para chamada';
  end if;
  -- a função só devolve id, nome e idade
  if (select string_agg(t.nome, ',' order by t.nome)
      from pg_proc p, unnest(p.proargnames, p.proargmodes::text[]) as t(nome, modo)
      where p.proname = 'equipe_alunos_da_turma' and t.modo = 't') is distinct from 'id,idade,nome_completo' then
    raise exception 'FALHA: equipe_alunos_da_turma devolve colunas além de id, nome e idade';
  end if;
  -- professor continua conseguindo registrar presença
  insert into public.chamadas (id, turma_id, data) values ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', current_date);
  insert into public.presencas (chamada_id, aluno_id, turma_id, data, status)
  values ('30000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', current_date, 'presente');
end $$;
rollback;

-- ------------------------------------------------------------ recepção
begin;
select pg_temp.como('00000000-0000-0000-0000-0000000000a2');
do $$ begin
  if (select count(*) from public.alunos) <> 2 then raise exception 'FALHA: recepção não lê alunos'; end if;
  if (select count(*) from public.lista_espera) <> 1 then raise exception 'FALHA: recepção não lê lista de espera'; end if;
  begin
    perform * from public.diagnostico_equipe();
    raise exception 'FALHA: recepção executa diagnóstico de administrador';
  exception when insufficient_privilege then null;
  end;
end $$;
rollback;

-- ------------------------------------------------------------ usuário sem perfil (cadastro aberto)
begin;
select pg_temp.como('00000000-0000-0000-0000-0000000000c1');
do $$ begin
  if (select count(*) from public.alunos) <> 0 then raise exception 'FALHA: usuário sem perfil lê alunos'; end if;
  begin
    insert into public.perfis (user_id, nome, perfil) values ('00000000-0000-0000-0000-0000000000c1', 'x', 'Administrador');
    raise exception 'FALHA: usuário sem perfil se promove a Administrador';
  exception when insufficient_privilege then null;
  end;
  begin
    truncate public.avisos;
    raise exception 'FALHA: authenticated consegue TRUNCATE';
  exception when insufficient_privilege then null;
  end;
end $$;
rollback;

-- ------------------------------------------------------------ aluno (M-01, B-02)
begin;
select pg_temp.como('00000000-0000-0000-0000-0000000000b1');
do $$ begin
  if (select count(*) from public.alunos) <> 0 then raise exception 'FALHA: aluno lê tabela alunos'; end if;
  if (select count(*) from public.perfis) <> 0 then raise exception 'FALHA: aluno lê perfis'; end if;

  begin
    perform * from public.portal_enviar_documento('10000000-0000-0000-0000-000000000001', 'atestado',
      array['x.pdf'], array['10000000-0000-0000-0000-000000000002/atestado-2.pdf'], true);
    raise exception 'FALHA: aluno registra arquivo de outro aluno';
  exception when invalid_parameter_value then null;
  end;

  begin
    perform * from public.portal_enviar_documento('10000000-0000-0000-0000-000000000001', 'xyz',
      array['x.pdf'], array['10000000-0000-0000-0000-000000000001/atestado-1.pdf'], true);
    raise exception 'FALHA: aluno envia tipo inválido';
  exception when invalid_parameter_value then null;
  end;

  begin
    perform * from public.portal_enviar_documento('10000000-0000-0000-0000-000000000001', 'atestado',
      array['x.pdf'], array['10000000-0000-0000-0000-000000000001/nao-existe.pdf'], true);
    raise exception 'FALHA: aluno registra arquivo inexistente';
  exception when invalid_parameter_value then null;
  end;

  begin
    perform * from public.portal_enviar_documento('10000000-0000-0000-0000-000000000002', 'atestado',
      array['x.pdf'], array['10000000-0000-0000-0000-000000000002/atestado-2.pdf'], true);
    raise exception 'FALHA: aluno envia documento em nome de outro';
  exception when insufficient_privilege then null;
  end;

  -- caminho legítimo continua funcionando
  perform * from public.portal_enviar_documento('10000000-0000-0000-0000-000000000001', 'atestado',
    array['atestado.pdf'], array['10000000-0000-0000-0000-000000000001/atestado-1.pdf'], true);
  if (select count(*) from public.documentos_aluno) <> 1 then raise exception 'FALHA: envio legítimo não gravou'; end if;
end $$;
rollback;

-- Cancelamento não devolve caminho de outro aluno, mesmo com registro antigo adulterado.
begin;
insert into public.documentos_aluno (id, aluno_id, tipo, nome_arquivo, url, status) values
  ('40000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 'atestado',
   array['a.pdf', 'b.pdf'],
   array['10000000-0000-0000-0000-000000000001/atestado-1.pdf', '10000000-0000-0000-0000-000000000002/atestado-2.pdf'],
   'pendente');
select pg_temp.como('00000000-0000-0000-0000-0000000000b1');
do $$
declare v text[];
begin
  select url into v from public.portal_cancelar_documento('10000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001');
  if v <> array['10000000-0000-0000-0000-000000000001/atestado-1.pdf'] then
    raise exception 'FALHA: cancelamento devolveu caminho fora da pasta do aluno: %', v;
  end if;
end $$;
rollback;

-- Push: aluno 2 não toma a inscrição do aluno 1.
begin;
insert into public.push_subscriptions (aluno_id, endpoint, p256dh, auth_key)
values ('10000000-0000-0000-0000-000000000001', 'https://push.exemplo.test/abc', 'k', 'a');
select pg_temp.como('00000000-0000-0000-0000-0000000000b2');
select public.portal_push_subscribir('10000000-0000-0000-0000-000000000002', 'https://push.exemplo.test/abc', 'k2', 'a2');
reset role;
do $$ begin
  if (select aluno_id from public.push_subscriptions where endpoint = 'https://push.exemplo.test/abc')
     <> '10000000-0000-0000-0000-000000000001' then
    raise exception 'FALHA: endpoint de push foi transferido para outro aluno';
  end if;
end $$;
rollback;

-- ------------------------------------------------------------ storage (M-02)
begin;
select pg_temp.como('00000000-0000-0000-0000-0000000000b1');
do $$ begin
  begin
    insert into storage.objects (bucket_id, name) values ('documentos-aluno', '10000000-0000-0000-0000-000000000002/invasao.pdf');
    raise exception 'FALHA: aluno envia arquivo para a pasta de outro';
  exception when insufficient_privilege then null;
  end;
  if (select count(*) from storage.objects) <> 1 then raise exception 'FALHA: aluno vê arquivos de outro aluno'; end if;
  -- já existe 1 objeto nas últimas 24h; cabem mais 9
  for i in 1..9 loop
    insert into storage.objects (bucket_id, name) values ('documentos-aluno', format('10000000-0000-0000-0000-000000000001/x-%s.pdf', i));
  end loop;
  begin
    insert into storage.objects (bucket_id, name) values ('documentos-aluno', '10000000-0000-0000-0000-000000000001/x-11.pdf');
    raise exception 'FALHA: limite de 10 uploads por 24h não aplicado';
  exception when insufficient_privilege then null;
  end;
end $$;
rollback;

-- ------------------------------------------------------------ backup (M-05)
begin;
select pg_temp.como('00000000-0000-0000-0000-0000000000a1');
do $$
declare v text;
begin
  select gerado_por into v from public.diagnostico_registrar_backup('geral', array['alunos'], 'Outra Pessoa');
  if v not like 'Admin Teste (%' then raise exception 'FALHA: autor do backup não vem de auth.uid(): %', v; end if;
  begin
    insert into public.backups_log (tipo, gerado_por) values ('x', 'forjado');
    raise exception 'FALHA: insert direto em backups_log permitido';
  exception when insufficient_privilege then null;
  end;
end $$;
rollback;

-- ------------------------------------------------------------ RLS em todas as tabelas
do $$ begin
  if exists (select 1 from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' and not relrowsecurity) then
    raise exception 'FALHA: tabela em public sem RLS';
  end if;
  if to_regclass('public._staging_cadastro_check') is not null then
    raise exception 'FALHA: _staging_cadastro_check ainda existe';
  end if;
end $$;

-- ------------------------------------------------------------ anon sem escrita (Etapa 5)
-- anon só lê avisos; nenhuma tabela, nem as criadas depois, aceita escrita.
begin;
create table public._teste_privilegio_padrao (id int);
do $$
declare
  t regclass;
  priv text;
begin
  for t in select c.oid::regclass from pg_class c
           where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v', 'm', 'f') loop
    foreach priv in array array['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER'] loop
      if has_table_privilege('anon', t, priv) then
        raise exception 'FALHA: anon tem % em %', priv, t;
      end if;
    end loop;
    if has_table_privilege('anon', t, 'SELECT') <> (t = 'public.avisos'::regclass) then
      raise exception 'FALHA: SELECT de anon em % fora do esperado', t;
    end if;
  end loop;
end $$;
rollback;

select 'rls_seguranca: todos os testes passaram' as resultado;
