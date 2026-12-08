-- Magic bytes dos documentos (auditoria 2026-12-08, Etapa 8, item 7).
--
-- O bucket documentos-aluno só conferia o Content-Type DECLARADO pelo
-- navegador: um HTML renomeado para .pdf e enviado como application/pdf
-- virava documento. Agora:
--   * a Edge Function verificar-arquivo-documento lê os primeiros bytes de
--     cada arquivo (com o JWT de quem enviou), confere PDF/JPEG/PNG e grava
--     o objeto em arquivos_verificados (só service_role);
--   * portal_enviar_documento e admin_registrar_documento só aceitam
--     caminhos cujo objeto ATUAL foi verificado: apagar e reenviar outro
--     arquivo com o mesmo nome gera outro id e invalida a verificação.
-- Os corpos das RPCs são os de 20261208140000 e 20261208130000; muda só a
-- checagem de existência do arquivo.

create table if not exists public.arquivos_verificados (
  objeto_id uuid primary key,
  caminho text not null,
  tipo text not null,
  verificado_em timestamptz not null default now(),
  constraint arquivos_verificados_caminho_tamanho check (char_length(caminho) <= 1000),
  constraint arquivos_verificados_tipo_tamanho check (char_length(tipo) <= 10),
  constraint arquivos_verificados_tipo_valido check (tipo in ('pdf', 'jpeg', 'png'))
);

alter table public.arquivos_verificados enable row level security;
revoke all on table public.arquivos_verificados from public, anon, authenticated;
grant all on table public.arquivos_verificados to service_role;

-- id e data de criação do objeto no bucket, para a Edge Function.
create or replace function public.info_arquivo_documento(p_caminho text)
returns table(id uuid, criado_em timestamptz)
language sql
stable
security definer
set search_path to ''
as $function$
  select o.id, o.created_at
  from storage.objects o
  where o.bucket_id = 'documentos-aluno' and o.name = p_caminho;
$function$;

-- Grava a verificação só se p_objeto_id ainda for o objeto daquele caminho.
create or replace function public.registrar_arquivo_verificado(
  p_caminho text,
  p_tipo text,
  p_objeto_id uuid
)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if p_tipo is null or p_tipo not in ('pdf', 'jpeg', 'png') then
    raise exception 'Tipo de arquivo inválido.' using errcode = '22023';
  end if;

  if not exists (
    select 1 from storage.objects o
    where o.bucket_id = 'documentos-aluno' and o.name = p_caminho and o.id = p_objeto_id
  ) then
    raise exception 'Arquivo inválido.' using errcode = '22023';
  end if;

  insert into public.arquivos_verificados (objeto_id, caminho, tipo)
  values (p_objeto_id, p_caminho, p_tipo)
  on conflict (objeto_id) do update
    set caminho = excluded.caminho, tipo = excluded.tipo, verificado_em = now();
end;
$function$;

revoke all on function public.info_arquivo_documento(text) from public, anon, authenticated;
revoke all on function public.registrar_arquivo_verificado(text, text, uuid) from public, anon, authenticated;
grant execute on function public.info_arquivo_documento(text) to service_role;
grant execute on function public.registrar_arquivo_verificado(text, text, uuid) to service_role;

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

  -- Serializa os envios do mesmo aluno: sem isto, duas chamadas simultâneas
  -- passavam juntas pela checagem de pendente/limite diário abaixo.
  perform pg_advisory_xact_lock(hashtext(p_aluno_id::text));

  if p_tipo is null or p_tipo not in ('atestado', 'par_q') then
    raise exception 'Tipo de documento inválido.' using errcode = '22023';
  end if;

  v_qtd := coalesce(array_length(p_urls, 1), 0);
  if v_qtd < 1 or v_qtd > 2 or v_qtd <> coalesce(array_length(p_nomes_arquivo, 1), 0) then
    raise exception 'Envie de 1 a 2 arquivos.' using errcode = '22023';
  end if;

  -- O arquivo precisa existir no bucket E ter o conteúdo (magic bytes)
  -- conferido pela Edge Function verificar-arquivo-documento.
  if exists (
    select 1
    from unnest(p_urls) as u(caminho)
    where u.caminho is null
       or u.caminho not like p_aluno_id::text || '/%'
       or u.caminho like '%..%'
       or not exists (
         select 1 from storage.objects o
         join public.arquivos_verificados v on v.objeto_id = o.id and v.caminho = o.name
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

  -- O arquivo precisa existir no bucket E ter o conteúdo (magic bytes)
  -- conferido pela Edge Function verificar-arquivo-documento.
  if exists (
    select 1
    from unnest(p_urls) as u(caminho)
    where u.caminho is null
       or u.caminho not like p_aluno_id::text || '/%'
       or u.caminho like '%..%'
       or not exists (
         select 1 from storage.objects o
         join public.arquivos_verificados v on v.objeto_id = o.id and v.caminho = o.name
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
