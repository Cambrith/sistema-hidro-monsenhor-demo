-- Contador de tentativas do login do aluno (auditoria fase 1, itens 5 e 8c).
-- Roda depois das migrações, em scripts/testar-banco.sh. A rajada simultânea
-- fica em 31_login_aluno_rajada.sh (precisa de várias conexões).

\set ON_ERROR_STOP on

-- Só a service role (Edge Function) mexe no contador.
do $$
declare
  f text;
  papel text;
begin
  foreach f in array array[
    'public.consumir_tentativa_login_aluno(text,integer,integer)',
    'public.devolver_tentativas_login_aluno(text,integer)'
  ] loop
    foreach papel in array array['anon', 'authenticated'] loop
      if has_function_privilege(papel, f, 'execute') then
        raise exception 'FALHA: % executa %', papel, f;
      end if;
    end loop;
    if not has_function_privilege('service_role', f, 'execute') then
      raise exception 'FALHA: service_role não executa %', f;
    end if;
  end loop;
end $$;

-- Sequência: libera até o limite, bloqueia a seguinte e não conta durante o
-- bloqueio; bloqueio vencido recomeça do zero; devolver desconta.
begin;
do $$
declare
  r record;
  i int;
begin
  for i in 1..6 loop
    select * into r from public.consumir_tentativa_login_aluno('teste-seq', 6, 300);
    if not r.permitido then raise exception 'FALHA: tentativa % bloqueada antes do limite', i; end if;
  end loop;

  select * into r from public.consumir_tentativa_login_aluno('teste-seq', 6, 300);
  if r.permitido or r.segundos_restantes < 1 then
    raise exception 'FALHA: a tentativa acima do limite não bloqueou';
  end if;

  select * into r from public.consumir_tentativa_login_aluno('teste-seq', 6, 300);
  if r.permitido then raise exception 'FALHA: chave bloqueada voltou a liberar'; end if;

  update public.tentativas_login_aluno set bloqueado_ate = now() - interval '1 second' where chave = 'teste-seq';
  select * into r from public.consumir_tentativa_login_aluno('teste-seq', 6, 300);
  if not r.permitido then raise exception 'FALHA: bloqueio vencido não libera'; end if;
  if (select falhas from public.tentativas_login_aluno where chave = 'teste-seq') <> 1 then
    raise exception 'FALHA: bloqueio vencido não recomeçou a contagem';
  end if;

  perform public.devolver_tentativas_login_aluno('teste-seq', 2);
  if (select falhas from public.tentativas_login_aluno where chave = 'teste-seq') <> 0 then
    raise exception 'FALHA: devolver não descontou (nem parou em zero)';
  end if;

  begin
    perform public.consumir_tentativa_login_aluno(repeat('x', 200), 6, 300);
    raise exception 'FALHA: chave gigante aceita';
  exception when invalid_parameter_value then null;
  end;
end $$;
rollback;

select 'login_aluno: todos os testes passaram' as resultado;
