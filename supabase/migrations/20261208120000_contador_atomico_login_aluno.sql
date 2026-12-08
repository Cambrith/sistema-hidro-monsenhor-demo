-- Auditoria fase 1, itens 5d e 8c: contador atômico do login do aluno.
--
-- A Edge Function lia o contador e depois gravava falhas + 1: uma rajada de
-- pedidos simultâneos lia o mesmo valor e contava como uma tentativa só,
-- furando o bloqueio do terceiro fator. Agora cada pedido consome uma
-- tentativa num único INSERT ... ON CONFLICT DO UPDATE (a linha fica travada
-- até o fim do comando) ANTES de conferir os dados; o acerto zera a chave.
--
-- Regra: libera até p_maximo tentativas; a seguinte bloqueia por
-- p_bloqueio_segundos e zera a contagem. Durante o bloqueio nada é contado.
-- Bloqueio vencido recomeça a contagem do 1.

create or replace function public.consumir_tentativa_login_aluno(
  p_chave text,
  p_maximo integer,
  p_bloqueio_segundos integer
)
returns table (permitido boolean, segundos_restantes integer)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_bloqueado_ate timestamptz;
begin
  if p_chave is null or length(p_chave) > 128 or p_maximo is null or p_maximo < 1
     or p_bloqueio_segundos is null or p_bloqueio_segundos < 1 then
    raise exception 'Parâmetros inválidos.' using errcode = '22023';
  end if;

  insert into tentativas_login_aluno as t (chave, falhas, bloqueado_ate, atualizado_em)
  values (p_chave, 1, null, now())
  on conflict (chave) do update set
    falhas = case
      when t.bloqueado_ate > now() then t.falhas
      when t.bloqueado_ate is not null then 1
      when t.falhas + 1 > p_maximo then 0
      else t.falhas + 1
    end,
    bloqueado_ate = case
      when t.bloqueado_ate > now() then t.bloqueado_ate
      when t.bloqueado_ate is null and t.falhas + 1 > p_maximo
        then now() + make_interval(secs => p_bloqueio_segundos)
      else null
    end,
    atualizado_em = now()
  returning t.bloqueado_ate into v_bloqueado_ate;

  if v_bloqueado_ate is not null and v_bloqueado_ate > now() then
    return query select false, greatest(1, ceil(extract(epoch from v_bloqueado_ate - now()))::integer);
  else
    return query select true, 0;
  end if;
end;
$$;

-- Desconta tentativas de uma chave (usado no IP depois de um login certo,
-- para escolas com vários alunos atrás do mesmo IP). Não mexe em bloqueio ativo.
create or replace function public.devolver_tentativas_login_aluno(
  p_chave text,
  p_quantidade integer
)
returns void
language sql
security definer
set search_path = public
as $$
  update tentativas_login_aluno
  set falhas = greatest(0, falhas - greatest(p_quantidade, 0)),
      atualizado_em = now()
  where chave = p_chave
    and (bloqueado_ate is null or bloqueado_ate <= now());
$$;

revoke execute on function public.consumir_tentativa_login_aluno(text, integer, integer) from public, anon, authenticated;
revoke execute on function public.devolver_tentativas_login_aluno(text, integer) from public, anon, authenticated;
grant execute on function public.consumir_tentativa_login_aluno(text, integer, integer) to service_role;
grant execute on function public.devolver_tentativas_login_aluno(text, integer) to service_role;
