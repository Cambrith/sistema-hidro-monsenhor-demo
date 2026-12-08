-- Transições de status de documento (auditoria 2026-12-08, Etapa 6, item 4a).
-- Válidas: pendente -> aprovado | rejeitado; aprovado -> rejeitado.
-- Rejeitar um aprovado limpa a validade do cadastro, salvo se houver outro
-- documento aprovado mais recente do mesmo tipo. Rejeitado não volta a
-- aprovado (exige novo envio). Dados fictícios, transação desfeita no fim.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000042a1', 'admin42@exemplo.test');
insert into public.perfis (user_id, nome, perfil) values
  ('00000000-0000-0000-0000-0000000042a1', 'Admin Teste 42', 'Administrador');

insert into public.alunos (id, nome_completo, nascimento, idade, modalidade, whatsapp, cpf, parq_validade) values
  ('42000000-0000-0000-0000-000000000001', 'Aluno Ficticio Quarenta e Dois', '2013-01-01', 13, 'Natação', '000', '420.000.000-01', '2027-06-30');

insert into public.documentos_aluno (id, aluno_id, tipo, nome_arquivo, url, status, criado_em) values
  ('42000000-0000-0000-0000-0000000000d1', '42000000-0000-0000-0000-000000000001', 'atestado', array['a.pdf'], array['x/a.pdf'], 'pendente', now() - interval '3 days'),
  ('42000000-0000-0000-0000-0000000000d2', '42000000-0000-0000-0000-000000000001', 'atestado', array['b.pdf'], array['x/b.pdf'], 'aprovado', now() - interval '1 day'),
  ('42000000-0000-0000-0000-0000000000d3', '42000000-0000-0000-0000-000000000001', 'par_q', array['c.pdf'], array['x/c.pdf'], 'pendente', now());

create function pg_temp.como42() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000042a1', 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end;
$$;

-- Chama admin_atualizar_documento e devolve o SQLSTATE (ou 'ok').
create function pg_temp.atualizar(p_doc uuid, p_status text, p_validade date default null)
returns text language plpgsql as $$
begin
  perform public.admin_atualizar_documento(p_doc, p_status, 'observação de teste', p_validade);
  return 'ok';
exception when others then
  return sqlstate;
end;
$$;

grant execute on function pg_temp.atualizar(uuid, text, date) to authenticated;

select pg_temp.como42();
do $$
declare
  d1 uuid := '42000000-0000-0000-0000-0000000000d1';
  d2 uuid := '42000000-0000-0000-0000-0000000000d2';
  d3 uuid := '42000000-0000-0000-0000-0000000000d3';
  aluno uuid := '42000000-0000-0000-0000-000000000001';
  r text;
begin
  -- pendente -> aprovado grava a validade.
  r := pg_temp.atualizar(d1, 'aprovado', '2027-03-31');
  if r <> 'ok' then raise exception 'FALHA: pendente -> aprovado recusado (%)', r; end if;
  if (select atestado_validade from public.alunos where id = aluno) is distinct from '2027-03-31'::date then
    raise exception 'FALHA: aprovar não gravou a validade';
  end if;

  -- aprovado -> rejeitado com outro aprovado MAIS RECENTE do mesmo tipo (d2):
  -- a validade continua.
  r := pg_temp.atualizar(d1, 'rejeitado');
  if r <> 'ok' then raise exception 'FALHA: aprovado -> rejeitado recusado (%)', r; end if;
  if (select atestado_validade from public.alunos where id = aluno) is null then
    raise exception 'FALHA: validade apagada mesmo havendo aprovado mais recente';
  end if;

  -- aprovado -> rejeitado sem outro aprovado mais recente: limpa a validade
  -- do tipo e não mexe no outro tipo.
  r := pg_temp.atualizar(d2, 'rejeitado');
  if r <> 'ok' then raise exception 'FALHA: aprovado -> rejeitado recusado (%)', r; end if;
  if (select atestado_validade from public.alunos where id = aluno) is not null then
    raise exception 'FALHA: rejeitar o último aprovado não limpou a validade';
  end if;
  if (select parq_validade from public.alunos where id = aluno) is distinct from '2027-06-30'::date then
    raise exception 'FALHA: rejeitar atestado mexeu na validade do PAR-Q';
  end if;

  -- Transições inválidas: 22023 e nada muda.
  r := pg_temp.atualizar(d2, 'aprovado', '2027-12-31');
  if r <> '22023' then raise exception 'FALHA: rejeitado -> aprovado deu %', r; end if;
  r := pg_temp.atualizar(d2, 'rejeitado');
  if r <> '22023' then raise exception 'FALHA: rejeitado -> rejeitado deu %', r; end if;
  if (select status from public.documentos_aluno where id = d2) <> 'rejeitado'
     or (select atestado_validade from public.alunos where id = aluno) is not null then
    raise exception 'FALHA: transição inválida alterou dados';
  end if;

  r := pg_temp.atualizar(d3, 'pendente');
  if r <> '22023' then raise exception 'FALHA: status pendente aceito (%)', r; end if;

  -- pendente -> rejeitado não mexe na validade.
  r := pg_temp.atualizar(d3, 'rejeitado');
  if r <> 'ok' then raise exception 'FALHA: pendente -> rejeitado recusado (%)', r; end if;
  if (select parq_validade from public.alunos where id = aluno) is distinct from '2027-06-30'::date then
    raise exception 'FALHA: rejeitar pendente mexeu na validade';
  end if;
end $$;
reset role;

-- aprovado -> aprovado também é inválido (mudar validade exige novo envio
-- ou registro manual).
update public.documentos_aluno set status = 'aprovado' where id = '42000000-0000-0000-0000-0000000000d3';
select pg_temp.como42();
do $$ begin
  if pg_temp.atualizar('42000000-0000-0000-0000-0000000000d3', 'aprovado', '2028-01-01') <> '22023' then
    raise exception 'FALHA: aprovado -> aprovado aceito';
  end if;
end $$;
reset role;

rollback;

select 'documento_transicoes: todos os testes passaram' as resultado;
