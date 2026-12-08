-- Transições de status de documento (auditoria 2026-12-08, Etapa 6, item 4a).
--
-- admin_atualizar_documento gravava o status pedido sem olhar o anterior:
-- um documento rejeitado podia ser reaprovado, e rejeitar um aprovado
-- deixava a validade no cadastro do aluno como se ele continuasse em dia.
-- Agora só valem:
--   pendente -> aprovado | rejeitado
--   aprovado -> rejeitado
-- Qualquer outra transição dá 22023 (rejeitado exige novo envio). Ao
-- rejeitar um aprovado, a validade do tipo é apagada, salvo se houver outro
-- documento aprovado mais recente do mesmo tipo para o aluno.

create or replace function public.admin_atualizar_documento(
  p_documento_id uuid, p_status text, p_observacao text, p_validade date default null)
returns void
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_perfil text;
  v_aluno_id uuid;
  v_tipo text;
  v_status text;
  v_criado_em timestamptz;
  v_campo text;
begin
  v_perfil := admin_perfil_atual();
  if v_perfil is null or v_perfil not in ('Administrador', 'Recepção') then
    raise exception 'Acesso negado.' using errcode = '42501';
  end if;

  if p_status is null or p_status not in ('aprovado', 'rejeitado') then
    raise exception 'Status inválido: %', p_status using errcode = '22023';
  end if;

  -- Trava a linha: duas análises simultâneas do mesmo documento não podem
  -- partir do mesmo status anterior.
  select da.aluno_id, da.tipo, da.status, da.criado_em
    into v_aluno_id, v_tipo, v_status, v_criado_em
  from documentos_aluno da where da.id = p_documento_id
  for update;

  if v_aluno_id is null then
    raise exception 'Documento não encontrado';
  end if;

  if not ((v_status = 'pendente' and p_status in ('aprovado', 'rejeitado'))
          or (v_status = 'aprovado' and p_status = 'rejeitado')) then
    raise exception 'Este documento já está %. Para mudar, o aluno precisa enviar um novo.', v_status
      using errcode = '22023';
  end if;

  if p_status = 'aprovado' and p_validade is null then
    raise exception 'Validade é obrigatória para aprovar';
  end if;

  v_campo := case v_tipo when 'par_q' then 'parq_validade' when 'atestado' then 'atestado_validade' else null end;
  if v_campo is null then
    raise exception 'Tipo de documento desconhecido: %', v_tipo;
  end if;

  update documentos_aluno da set status = p_status, observacao = p_observacao
  where da.id = p_documento_id;

  if p_status = 'aprovado' then
    execute format('update alunos set %I = $1 where id = $2', v_campo) using p_validade, v_aluno_id;
  elsif v_status = 'aprovado' and not exists (
    select 1 from documentos_aluno da
    where da.aluno_id = v_aluno_id
      and da.tipo = v_tipo
      and da.status = 'aprovado'
      and da.id <> p_documento_id
      and da.criado_em > v_criado_em
  ) then
    execute format('update alunos set %I = null where id = $1', v_campo) using v_aluno_id;
  end if;
end;
$function$;
