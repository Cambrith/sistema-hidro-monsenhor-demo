-- Caminhos de arquivo nas RPCs da equipe (auditoria 2026-12-08, Etapa 3).
--
-- admin_registrar_documento gravava p_urls como vinham: a recepção podia
-- registrar, num aluno, o caminho do arquivo de OUTRO aluno (ou uma URL
-- qualquer), e a exclusão desse documento pela Edge Function
-- admin-excluir-documento apagaria, com service role, o arquivo alheio.
-- Agora cada caminho precisa estar na pasta do próprio aluno, sem "..", e
-- existir no bucket — a mesma regra de portal_enviar_documento.
--
-- admin_excluir_documento passa a devolver também o aluno_id e só os
-- caminhos da pasta dele, para a Edge Function conferir de novo antes de
-- apagar. A Edge Function antiga continua funcionando (lê só "url").

create or replace function public.admin_registrar_documento(
  p_aluno_id uuid,
  p_tipo text,
  p_nomes_arquivo text[],
  p_urls text[],
  p_validade date,
  p_observacao text default null
)
returns table(id uuid, tipo text, status text, nome_arquivo text[], url text[], observacao text, criado_em timestamptz)
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_perfil text;
  v_campo text;
  v_qtd int;
begin
  v_perfil := admin_perfil_atual();
  if v_perfil is null or v_perfil not in ('Administrador', 'Recepção') then
    raise exception 'Acesso negado.' using errcode = '42501';
  end if;

  if p_tipo not in ('atestado', 'par_q') then
    raise exception 'Tipo de documento inválido: %', p_tipo;
  end if;

  if p_validade is null then
    raise exception 'Validade é obrigatória.';
  end if;

  if p_nomes_arquivo is null or array_length(p_nomes_arquivo, 1) is null then
    raise exception 'É necessário anexar ao menos um arquivo.';
  end if;

  if not exists (select 1 from alunos where alunos.id = p_aluno_id) then
    raise exception 'Aluno não encontrado.';
  end if;

  v_qtd := coalesce(array_length(p_urls, 1), 0);
  if v_qtd < 1 or v_qtd <> coalesce(array_length(p_nomes_arquivo, 1), 0) then
    raise exception 'Arquivos inválidos.' using errcode = '22023';
  end if;

  if exists (
    select 1
    from unnest(p_urls) as u(caminho)
    where u.caminho is null
       or u.caminho not like p_aluno_id::text || '/%'
       or u.caminho like '%..%'
       or not exists (
         select 1 from storage.objects o
         where o.bucket_id = 'documentos-aluno' and o.name = u.caminho
       )
  ) then
    raise exception 'Arquivo inválido.' using errcode = '22023';
  end if;

  if exists (select 1 from unnest(p_nomes_arquivo) as n(nome) where n.nome is null or length(n.nome) > 255) then
    raise exception 'Nome de arquivo inválido.' using errcode = '22023';
  end if;

  v_campo := case p_tipo
    when 'par_q' then 'parq_validade'
    when 'atestado' then 'atestado_validade'
  end;

  execute format('update alunos set %I = $1 where id = $2', v_campo)
    using p_validade, p_aluno_id;

  return query
  insert into documentos_aluno as da (aluno_id, tipo, nome_arquivo, url, status, observacao)
  values (
    p_aluno_id,
    p_tipo,
    p_nomes_arquivo,
    p_urls,
    'aprovado',
    coalesce(nullif(trim(p_observacao), ''), 'Registrado manualmente pela secretaria (documento físico).')
  )
  returning da.id, da.tipo, da.status, da.nome_arquivo, da.url, da.observacao, da.criado_em;
end;
$function$;

-- Muda o tipo de retorno: precisa recriar (e refazer as permissões).
drop function if exists public.admin_excluir_documento(uuid);

create function public.admin_excluir_documento(p_documento_id uuid)
returns table(aluno_id uuid, url text[])
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_perfil text;
  v_aluno_id uuid;
  v_tipo text;
  v_status text;
  v_campo text;
  v_urls text[];
begin
  v_perfil := admin_perfil_atual();
  if v_perfil is null or v_perfil <> 'Administrador' then
    raise exception 'Acesso negado.' using errcode = '42501';
  end if;

  select da.aluno_id, da.tipo, da.status into v_aluno_id, v_tipo, v_status
  from documentos_aluno da
  where da.id = p_documento_id;

  if v_aluno_id is null then
    raise exception 'Documento não encontrado';
  end if;

  if v_status = 'aprovado' then
    v_campo := case v_tipo
      when 'par_q' then 'parq_validade'
      when 'atestado' then 'atestado_validade'
      else null
    end;
    if v_campo is not null then
      execute format('update alunos set %I = null where id = $1', v_campo) using v_aluno_id;
    end if;
  end if;

  delete from documentos_aluno da
  where da.id = p_documento_id
  returning da.url into v_urls;

  -- Só devolve (para a Edge Function apagar do Storage) caminhos da pasta
  -- do próprio aluno.
  return query
  select v_aluno_id, coalesce(array_agg(u.caminho), '{}'::text[])
  from unnest(v_urls) as u(caminho)
  where u.caminho like v_aluno_id::text || '/%' and u.caminho not like '%..%';
end;
$function$;

revoke all on function public.admin_excluir_documento(uuid) from public, anon;
grant execute on function public.admin_excluir_documento(uuid) to authenticated, service_role;
