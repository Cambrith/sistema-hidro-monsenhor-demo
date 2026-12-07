-- Testa o script manual supabase/manual/exigir_aal2_administrador.sql dentro
-- de uma transação desfeita no fim (não altera o banco de teste para os
-- demais arquivos). Usa os usuários fictícios criados em 10_rls_seguranca.sql.

\set ON_ERROR_STOP on

begin;
\ir ../manual/exigir_aal2_administrador.sql

create function pg_temp.como_aal(p_uid text, p_aal text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', p_aal)::text, true);
  execute 'set local role authenticated';
end;
$$;

-- Administrador só com senha (aal1): sem privilégio nenhum.
select pg_temp.como_aal('00000000-0000-0000-0000-0000000000a1', 'aal1');
do $$ begin
  if public.meu_perfil() is not null then raise exception 'FALHA: admin aal1 mantém perfil'; end if;
  if public.admin_perfil_atual() is not null then raise exception 'FALHA: admin aal1 em admin_perfil_atual'; end if;
  if (select count(*) from public.alunos) <> 0 then raise exception 'FALHA: admin aal1 lê alunos'; end if;
  begin
    perform public.admin_listar_documentos();
    raise exception 'FALHA: admin aal1 executa RPC de admin';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- Administrador com código TOTP (aal2): acesso normal.
select pg_temp.como_aal('00000000-0000-0000-0000-0000000000a1', 'aal2');
do $$ begin
  if public.meu_perfil() is distinct from 'Administrador' then raise exception 'FALHA: admin aal2 perdeu perfil'; end if;
  if (select count(*) from public.alunos) = 0 then raise exception 'FALHA: admin aal2 não lê alunos'; end if;
end $$;
reset role;

-- Recepção e Professor continuam iguais com aal1.
select pg_temp.como_aal('00000000-0000-0000-0000-0000000000a2', 'aal1');
do $$ begin
  if public.meu_perfil() is distinct from 'Recepção' then raise exception 'FALHA: recepção afetada'; end if;
  if (select count(*) from public.alunos) = 0 then raise exception 'FALHA: recepção perdeu leitura'; end if;
end $$;
reset role;
select pg_temp.como_aal('00000000-0000-0000-0000-0000000000a3', 'aal1');
do $$ begin
  if public.meu_perfil() is distinct from 'Professor' then raise exception 'FALHA: professor afetado'; end if;
end $$;
reset role;

rollback;

select 'mfa_manual: todos os testes passaram' as resultado;
