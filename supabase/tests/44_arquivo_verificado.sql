-- Só arquivo com conteúdo conferido vira documento (auditoria 2026-12-08,
-- Etapa 8, item 7). A Edge Function verificar-arquivo-documento lê os magic
-- bytes e registra o objeto em arquivos_verificados (só service_role); as
-- RPCs de envio e registro recusam caminho sem esse registro, ou com
-- registro de um objeto que foi apagado e substituído. Dados fictícios.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000044a2', 'recepcao44@exemplo.test'),
  ('00000000-0000-0000-0000-0000000044b1', 'aluno44@alunos.exemplo.test');
insert into public.perfis (user_id, nome, perfil) values
  ('00000000-0000-0000-0000-0000000044a2', 'Recepção Teste 44', 'Recepção');
insert into public.alunos (id, nome_completo, nascimento, idade, modalidade, whatsapp, cpf, auth_user_id) values
  ('44000000-0000-0000-0000-000000000001', 'Aluno Ficticio Quarenta e Quatro', '2013-01-01', 13, 'Natação', '000', '440.000.000-01', '00000000-0000-0000-0000-0000000044b1');
insert into storage.objects (id, bucket_id, name) values
  ('44000000-0000-0000-0000-0000000000f1', 'documentos-aluno', '44000000-0000-0000-0000-000000000001/atestado-1.pdf'),
  ('44000000-0000-0000-0000-0000000000f2', 'documentos-aluno', '44000000-0000-0000-0000-000000000001/par_q-2.png');

create function pg_temp.como44(p_uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end;
$$;

create function pg_temp.tenta(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'ok';
exception when others then
  return sqlstate;
end;
$$;
grant execute on function pg_temp.tenta(text) to authenticated, anon, service_role;

-- Só service_role registra ou lê a verificação.
do $$
declare
  papel text;
begin
  foreach papel in array array['anon', 'authenticated'] loop
    if has_function_privilege(papel, 'public.registrar_arquivo_verificado(text, text, uuid)', 'EXECUTE')
       or has_function_privilege(papel, 'public.info_arquivo_documento(text)', 'EXECUTE')
       or has_table_privilege(papel, 'public.arquivos_verificados', 'SELECT')
       or has_table_privilege(papel, 'public.arquivos_verificados', 'INSERT') then
      raise exception 'FALHA: % mexe na verificação de arquivos', papel;
    end if;
  end loop;
  if not has_function_privilege('service_role', 'public.registrar_arquivo_verificado(text, text, uuid)', 'EXECUTE')
     or not has_function_privilege('service_role', 'public.info_arquivo_documento(text)', 'EXECUTE') then
    raise exception 'FALHA: service_role não registra verificação';
  end if;
end $$;

-- Aluno: sem verificação, o envio é recusado.
select pg_temp.como44('00000000-0000-0000-0000-0000000044b1');
do $$ begin
  if pg_temp.tenta($q$select * from public.portal_enviar_documento('44000000-0000-0000-0000-000000000001', 'atestado', array['a.pdf'], array['44000000-0000-0000-0000-000000000001/atestado-1.pdf'])$q$) <> '22023' then
    raise exception 'FALHA: envio de arquivo não verificado aceito';
  end if;
end $$;
reset role;

-- Recepção: idem no registro manual.
select pg_temp.como44('00000000-0000-0000-0000-0000000044a2');
do $$ begin
  if pg_temp.tenta($q$select * from public.admin_registrar_documento('44000000-0000-0000-0000-000000000001', 'par_q', array['b.png'], array['44000000-0000-0000-0000-000000000001/par_q-2.png'], current_date + 365)$q$) <> '22023' then
    raise exception 'FALHA: registro manual de arquivo não verificado aceito';
  end if;
end $$;
reset role;

-- service_role registra: precisa do id atual do objeto.
set local role service_role;
do $$ begin
  if (select id from public.info_arquivo_documento('44000000-0000-0000-0000-000000000001/atestado-1.pdf')) is distinct from '44000000-0000-0000-0000-0000000000f1'::uuid then
    raise exception 'FALHA: info_arquivo_documento não devolveu o objeto';
  end if;
  if pg_temp.tenta($q$select public.registrar_arquivo_verificado('44000000-0000-0000-0000-000000000001/atestado-1.pdf', 'pdf', '44000000-0000-0000-0000-0000000000f9')$q$) <> '22023' then
    raise exception 'FALHA: registro com id de objeto errado aceito';
  end if;
  if pg_temp.tenta($q$select public.registrar_arquivo_verificado('44000000-0000-0000-0000-000000000001/atestado-1.pdf', 'html', '44000000-0000-0000-0000-0000000000f1')$q$) <> '22023' then
    raise exception 'FALHA: tipo fora de pdf/jpeg/png aceito';
  end if;
  perform public.registrar_arquivo_verificado('44000000-0000-0000-0000-000000000001/atestado-1.pdf', 'pdf', '44000000-0000-0000-0000-0000000000f1');
  perform public.registrar_arquivo_verificado('44000000-0000-0000-0000-000000000001/par_q-2.png', 'png', '44000000-0000-0000-0000-0000000000f2');
end $$;
reset role;

-- Objeto apagado e reenviado com o mesmo nome: a verificação antiga não vale.
delete from storage.objects where id = '44000000-0000-0000-0000-0000000000f2';
insert into storage.objects (id, bucket_id, name) values
  ('44000000-0000-0000-0000-0000000000f3', 'documentos-aluno', '44000000-0000-0000-0000-000000000001/par_q-2.png');

select pg_temp.como44('00000000-0000-0000-0000-0000000044a2');
do $$ begin
  if pg_temp.tenta($q$select * from public.admin_registrar_documento('44000000-0000-0000-0000-000000000001', 'par_q', array['b.png'], array['44000000-0000-0000-0000-000000000001/par_q-2.png'], current_date + 365)$q$) <> '22023' then
    raise exception 'FALHA: verificação de objeto substituído aceita';
  end if;
end $$;
reset role;

-- Verificado e atual: o envio do aluno passa.
select pg_temp.como44('00000000-0000-0000-0000-0000000044b1');
do $$ begin
  if (select count(*) from public.portal_enviar_documento('44000000-0000-0000-0000-000000000001', 'atestado', array['a.pdf'], array['44000000-0000-0000-0000-000000000001/atestado-1.pdf'])) <> 1 then
    raise exception 'FALHA: envio de arquivo verificado recusado';
  end if;
end $$;
reset role;

rollback;

select 'arquivo_verificado: todos os testes passaram' as resultado;
