-- Auditoria de segurança 2026-12-07 — M-01.
--
-- portal_enviar_documento gravava p_urls como vinham. Um aluno podia
-- registrar o caminho de um arquivo de OUTRO aluno e depois cancelar o
-- envio: a Edge Function portal-cancelar-documento apaga, com service
-- role, os caminhos devolvidos por portal_cancelar_documento — ou seja,
-- apagaria o arquivo alheio. Agora cada caminho precisa estar na pasta do
-- próprio aluno e existir no bucket; o cancelamento também só devolve
-- caminhos da pasta do aluno.

create or replace function public.portal_enviar_documento(
  p_aluno_id uuid,
  p_tipo text,
  p_nomes_arquivo text[],
  p_urls text[],
  p_forcar boolean default false
)
returns table(id uuid, tipo text, status text, nome_arquivo text[], url text[], observacao text, criado_em timestamp with time zone)
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_aluno_id uuid;
  v_pendentes_mesmo_tipo int;
  v_envios_24h int;
  v_validade date;
  v_qtd int;
begin
  select alunos.id into v_aluno_id from alunos where auth_user_id = auth.uid();
  if v_aluno_id is null or v_aluno_id != p_aluno_id then
    raise exception 'Acesso negado' using errcode = '42501';
  end if;

  if p_tipo is null or p_tipo not in ('atestado', 'par_q') then
    raise exception 'Tipo de documento inválido.' using errcode = '22023';
  end if;

  v_qtd := coalesce(array_length(p_urls, 1), 0);
  if v_qtd < 1 or v_qtd > 2 or v_qtd <> coalesce(array_length(p_nomes_arquivo, 1), 0) then
    raise exception 'Envie de 1 a 2 arquivos.' using errcode = '22023';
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

  if not p_forcar then
    if p_tipo = 'atestado' then
      select atestado_validade into v_validade from alunos where alunos.id = p_aluno_id;
    else
      select parq_validade into v_validade from alunos where alunos.id = p_aluno_id;
    end if;

    if v_validade is not null and v_validade > ((now() at time zone 'America/Sao_Paulo')::date + 30) then
      raise exception 'Documento ainda válido. Reenvio não é necessário.';
    end if;
  end if;

  select count(*) into v_pendentes_mesmo_tipo
  from documentos_aluno da
  where da.aluno_id = p_aluno_id and da.tipo = p_tipo and da.status = 'pendente';

  if v_pendentes_mesmo_tipo > 0 then
    raise exception 'Já existe um envio pendente desse tipo. Cancele-o antes de enviar outro.';
  end if;

  select count(*) into v_envios_24h
  from documentos_aluno da
  where da.aluno_id = p_aluno_id and da.criado_em > now() - interval '24 hours';

  if v_envios_24h >= 5 then
    raise exception 'Limite de envios diários atingido. Tente novamente amanhã.';
  end if;

  return query
  insert into documentos_aluno as da (aluno_id, tipo, nome_arquivo, url, status)
  values (p_aluno_id, p_tipo, p_nomes_arquivo, p_urls, 'pendente')
  returning da.id, da.tipo, da.status, da.nome_arquivo, da.url, da.observacao, da.criado_em;
end;
$function$;

create or replace function public.portal_cancelar_documento(p_aluno_id uuid, p_documento_id uuid)
returns table(url text[])
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_aluno_id uuid;
  v_urls text[];
begin
  select alunos.id into v_aluno_id from alunos where auth_user_id = auth.uid();
  if v_aluno_id is null or v_aluno_id != p_aluno_id then
    raise exception 'Acesso negado' using errcode = '42501';
  end if;

  select documentos_aluno.url into v_urls
  from documentos_aluno
  where documentos_aluno.id = p_documento_id
    and documentos_aluno.aluno_id = p_aluno_id
    and documentos_aluno.status = 'pendente';

  if v_urls is null then
    raise exception 'Documento não encontrado ou não pode ser cancelado.';
  end if;

  delete from documentos_aluno
  where documentos_aluno.id = p_documento_id
    and documentos_aluno.aluno_id = p_aluno_id
    and documentos_aluno.status = 'pendente';

  -- Só devolve (para a Edge Function apagar do Storage) caminhos da pasta
  -- do próprio aluno.
  return query
  select coalesce(array_agg(u.caminho), '{}'::text[])
  from unnest(v_urls) as u(caminho)
  where u.caminho like p_aluno_id::text || '/%' and u.caminho not like '%..%';
end;
$function$;
