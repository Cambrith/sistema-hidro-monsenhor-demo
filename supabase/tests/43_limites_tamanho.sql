-- Limites de tamanho nas colunas de texto (auditoria 2026-12-08, Etapa 7,
-- item 6). Toda coluna text/text[] de public tem CHECK de tamanho; acima do
-- limite dá check_violation, no limite passa. Dados fictícios, transação
-- desfeita no fim.

\set ON_ERROR_STOP on

begin;

-- Nenhuma coluna de texto de public fica sem limite (vale para as futuras).
do $$
declare
  faltando text;
begin
  select string_agg(c.table_name || '.' || c.column_name, ', ') into faltando
  from information_schema.columns c
  join information_schema.tables t using (table_schema, table_name)
  where c.table_schema = 'public' and t.table_type = 'BASE TABLE'
    and c.data_type in ('text', 'ARRAY', 'character varying')
    and not exists (
      select 1 from pg_constraint k
      where k.conrelid = format('public.%I', c.table_name)::regclass
        and k.contype = 'c' and k.convalidated
        and pg_get_constraintdef(k.oid) ~ ('(char_length|cardinality)\(\(?' || c.column_name || '\M')
    );
  if faltando is not null then
    raise exception 'FALHA: colunas sem limite de tamanho validado: %', faltando;
  end if;
end $$;

insert into public.alunos (id, nome_completo, nascimento, idade, modalidade, whatsapp, cpf) values
  ('43000000-0000-0000-0000-000000000001', 'Aluno Ficticio Quarenta e Tres', '2013-01-01', 13, 'Natação', '000', '430.000.000-01');
insert into public.turmas (id, nome, modalidade) values ('43000000-0000-0000-0000-0000000000f1', 'Turma 43', 'Natação');
insert into public.chamadas (id, turma_id, data) values ('43000000-0000-0000-0000-0000000000c1', '43000000-0000-0000-0000-0000000000f1', current_date);
insert into public.presencas (id, chamada_id, aluno_id, turma_id, data, status) values
  ('43000000-0000-0000-0000-0000000000e1', '43000000-0000-0000-0000-0000000000c1', '43000000-0000-0000-0000-000000000001', '43000000-0000-0000-0000-0000000000f1', current_date, 'presente');
insert into public.avisos (id, titulo, mensagem) values ('43000000-0000-0000-0000-0000000000a1', 'Aviso 43', 'texto');
insert into public.lista_espera (id, nome_aluno, nascimento, idade, modalidade, turno, whatsapp) values
  ('43000000-0000-0000-0000-0000000000b1', 'Pessoa Ficticia 43', '2015-05-05', 11, 'Natação', 'Manhã', '000');
insert into public.documentos_aluno (id, aluno_id, tipo, nome_arquivo, url, status) values
  ('43000000-0000-0000-0000-0000000000d1', '43000000-0000-0000-0000-000000000001', 'atestado', array['a.pdf'], array['x/a.pdf'], 'pendente');
insert into public.push_subscriptions (id, aluno_id, endpoint, p256dh, auth_key) values
  ('43000000-0000-0000-0000-000000000091', '43000000-0000-0000-0000-000000000001', 'https://push.exemplo.test/1', 'p', 'a');

-- Executa um comando e devolve o SQLSTATE (ou 'ok').
create function pg_temp.tenta(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'ok';
exception when others then
  return sqlstate;
end;
$$;

do $$
declare
  -- tabela, coluna, id, limite
  casos text[][] := array[
    array['alunos', 'nome_completo', '43000000-0000-0000-0000-000000000001', '200'],
    array['alunos', 'endereco', '43000000-0000-0000-0000-000000000001', '300'],
    array['alunos', 'observacoes', '43000000-0000-0000-0000-000000000001', '5000'],
    array['avisos', 'titulo', '43000000-0000-0000-0000-0000000000a1', '200'],
    array['avisos', 'mensagem', '43000000-0000-0000-0000-0000000000a1', '20000'],
    array['lista_espera', 'observacoes', '43000000-0000-0000-0000-0000000000b1', '2000'],
    array['documentos_aluno', 'observacao', '43000000-0000-0000-0000-0000000000d1', '1000'],
    array['chamadas', 'observacoes', '43000000-0000-0000-0000-0000000000c1', '2000'],
    array['presencas', 'observacao', '43000000-0000-0000-0000-0000000000e1', '1000'],
    array['push_subscriptions', 'p256dh', '43000000-0000-0000-0000-000000000091', '200'],
    array['push_subscriptions', 'auth_key', '43000000-0000-0000-0000-000000000091', '100']
  ];
  i int;
  r text;
  limite int;
begin
  for i in 1 .. array_length(casos, 1) loop
    limite := casos[i][4]::int;
    r := pg_temp.tenta(format('update public.%I set %I = repeat(''x'', %s) where id = %L',
                              casos[i][1], casos[i][2], limite, casos[i][3]));
    if r <> 'ok' then
      raise exception 'FALHA: %.% com % caracteres recusado (%)', casos[i][1], casos[i][2], limite, r;
    end if;
    r := pg_temp.tenta(format('update public.%I set %I = repeat(''x'', %s) where id = %L',
                              casos[i][1], casos[i][2], limite + 1, casos[i][3]));
    if r <> '23514' then
      raise exception 'FALHA: %.% com % caracteres deu % (esperado check_violation)', casos[i][1], casos[i][2], limite + 1, r;
    end if;
  end loop;

  -- Arrays de arquivos: no máximo 10 itens.
  r := pg_temp.tenta($q$update public.documentos_aluno set nome_arquivo = array_fill('a.pdf'::text, array[10]), url = array_fill('x/a.pdf'::text, array[10]) where id = '43000000-0000-0000-0000-0000000000d1'$q$);
  if r <> 'ok' then raise exception 'FALHA: 10 arquivos recusados (%)', r; end if;
  r := pg_temp.tenta($q$update public.documentos_aluno set nome_arquivo = array_fill('a.pdf'::text, array[11]) where id = '43000000-0000-0000-0000-0000000000d1'$q$);
  if r <> '23514' then raise exception 'FALHA: 11 nomes de arquivo deram %', r; end if;

  -- Inserção nova também é barrada.
  r := pg_temp.tenta($q$insert into public.avisos (titulo, mensagem) values (repeat('t', 201), 'x')$q$);
  if r <> '23514' then raise exception 'FALHA: insert com título de 201 caracteres deu %', r; end if;
end $$;

rollback;

select 'limites_tamanho: todos os testes passaram' as resultado;
