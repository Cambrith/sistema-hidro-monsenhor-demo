-- Esquema base do projeto, reconstruído em 2026-12-07 a partir do banco real
-- (catálogo do Postgres em produção), durante a auditoria de segurança.
--
-- Por que existe: as tabelas principais, suas policies e várias RPCs foram
-- criadas pelo painel do Supabase antes de 2026-07-12, sem migração. Sem
-- este arquivo, `supabase db reset` não reproduzia o banco e não dava para
-- revisar o controle de acesso pelo repositório (achado A-05).
--
-- Regras deste arquivo:
-- * Idempotente: `create table if not exists`, `create or replace function`
--   e policies criadas só se ainda não existirem. Rodar no banco real não
--   muda nada que já esteja lá.
-- * Contém o estado ANTERIOR às migrações seguintes. As migrações de
--   2026-07-12 em diante continuam valendo e corrigem o que vem daqui.
-- * Policies que as migrações seguintes removem com `drop policy` sem
--   `if exists` aparecem aqui como marcadores fechados (`using (false)`):
--   o corpo original (aberto) não é recriado de propósito.
-- * Colunas que migrações posteriores adicionam (avisos.urgente/turma_id)
--   e tabelas que elas criam ficam de fora.

-- ---------------------------------------------------------------- tabelas
create table if not exists public.alunos (
  id uuid default gen_random_uuid() not null primary key,
  nome_completo text not null,
  nascimento date not null,
  idade integer not null,
  modalidade text not null,
  turma text,
  responsavel text,
  telefone text,
  whatsapp text not null,
  email text,
  observacoes text,
  ativo boolean default true not null,
  criado_em timestamp with time zone default now() not null,
  cpf text,
  endereco text,
  complemento text,
  bairro text,
  cep text,
  nome_pai text,
  nome_mae text,
  telefone_fixo text,
  atestado_validade date,
  parq_validade date,
  nivel text,
  auth_user_id uuid references auth.users(id)
);
create index if not exists idx_alunos_auth_user_id on public.alunos (auth_user_id);

create table if not exists public.turmas (
  id uuid default gen_random_uuid() not null primary key,
  nome text not null,
  modalidade text not null,
  dia_semana text,
  horario_inicio time without time zone,
  horario_fim time without time zone,
  professor text,
  vagas_total integer default 0 not null,
  ativa boolean default true not null,
  criado_em timestamp with time zone default now() not null
);

create table if not exists public.alunos_turmas (
  id uuid default gen_random_uuid() not null primary key,
  aluno_id uuid not null references public.alunos(id) on delete cascade,
  turma_id uuid not null references public.turmas(id) on delete cascade,
  ativo boolean default true not null,
  criado_em timestamp with time zone default now() not null,
  constraint alunos_turmas_aluno_id_turma_id_key unique (aluno_id, turma_id)
);
create index if not exists idx_alunos_turmas_aluno_id on public.alunos_turmas (aluno_id);
create index if not exists idx_alunos_turmas_ativo on public.alunos_turmas (ativo);
create index if not exists idx_alunos_turmas_turma_id on public.alunos_turmas (turma_id);

create table if not exists public.perfis (
  id uuid default gen_random_uuid() not null primary key,
  user_id uuid references auth.users(id) on delete cascade,
  nome text not null,
  perfil text not null,
  ativo boolean default true not null,
  criado_em timestamp with time zone default now() not null,
  constraint perfis_user_id_key unique (user_id),
  constraint perfis_perfil_check check (perfil = any (array['Administrador', 'Recepção', 'Professor']))
);

create table if not exists public.avisos (
  id uuid default gen_random_uuid() not null primary key,
  titulo text not null,
  mensagem text not null,
  data date default current_date not null,
  importante boolean default false not null,
  publico boolean default true not null,
  created_at timestamp with time zone default now() not null,
  ativo boolean default true not null,
  visivel_portal boolean default false not null,
  resumo text
);

create table if not exists public.chamadas (
  id uuid default gen_random_uuid() not null primary key,
  turma_id uuid not null references public.turmas(id) on delete cascade,
  data date not null,
  observacoes text,
  criado_em timestamp with time zone default now() not null,
  constraint chamadas_turma_data_unique unique (turma_id, data)
);

create table if not exists public.presencas (
  id uuid default gen_random_uuid() not null primary key,
  chamada_id uuid not null references public.chamadas(id) on delete cascade,
  aluno_id uuid not null references public.alunos(id) on delete cascade,
  turma_id uuid not null references public.turmas(id) on delete cascade,
  data date not null,
  status text not null,
  observacao text,
  criado_em timestamp with time zone default now() not null,
  constraint presencas_chamada_aluno_unique unique (chamada_id, aluno_id),
  constraint presencas_status_check check (status = any (array['presente', 'falta', 'falta justificada']))
);

create table if not exists public.documentos_aluno (
  id uuid default gen_random_uuid() not null primary key,
  aluno_id uuid references public.alunos(id) on delete cascade,
  tipo text not null,
  nome_arquivo text[] not null,
  url text[] not null,
  status text default 'pendente' not null,
  observacao text,
  criado_em timestamp with time zone default now(),
  constraint documentos_aluno_status_check check (status = any (array['pendente', 'aprovado', 'rejeitado'])),
  constraint documentos_aluno_tipo_check check (tipo = any (array['atestado', 'par_q']))
);

create table if not exists public.ocorrencias_alunos (
  id uuid default gen_random_uuid() not null primary key,
  aluno_id uuid not null references public.alunos(id) on delete cascade,
  tipo text default 'Observação' not null,
  titulo text not null,
  descricao text not null,
  registrado_por text,
  criado_em timestamp with time zone default now() not null
);
create index if not exists idx_ocorrencias_alunos_aluno_id on public.ocorrencias_alunos (aluno_id);
create index if not exists idx_ocorrencias_alunos_criado_em on public.ocorrencias_alunos (criado_em);

create table if not exists public.lista_espera (
  id uuid default gen_random_uuid() not null,
  nome_aluno text not null,
  nascimento date not null,
  idade integer not null,
  modalidade text not null,
  turno text not null,
  escola_turma text,
  observacoes text,
  responsavel text,
  telefone text,
  whatsapp text not null,
  email text,
  status text default 'pendente' not null,
  criado_em date default current_date not null,
  created_at timestamp with time zone default now() not null,
  horario_interesse text,
  constraint pre_cadastros_pkey primary key (id)
);

alter table public.alunos enable row level security;
alter table public.turmas enable row level security;
alter table public.alunos_turmas enable row level security;
alter table public.perfis enable row level security;
alter table public.avisos enable row level security;
alter table public.chamadas enable row level security;
alter table public.presencas enable row level security;
alter table public.documentos_aluno enable row level security;
alter table public.ocorrencias_alunos enable row level security;
alter table public.lista_espera enable row level security;

-- ---------------------------------------------------------------- funções
create or replace function public.meu_perfil() returns text
language sql stable security definer set search_path to 'public' as $$
  select perfil from public.perfis where user_id = auth.uid() and ativo = true limit 1;
$$;

create or replace function public.eh_admin() returns boolean
language sql stable security definer set search_path to 'public' as $$
  select public.meu_perfil() = 'Administrador';
$$;

create or replace function public.eh_recepcao() returns boolean
language sql stable security definer set search_path to 'public' as $$
  select public.meu_perfil() = 'Recepção';
$$;

create or replace function public.eh_professor() returns boolean
language sql stable security definer set search_path to 'public' as $$
  select public.meu_perfil() = 'Professor';
$$;

create or replace function public.admin_perfil_atual() returns text
language sql stable security definer set search_path to 'public' as $$
  select perfil from perfis where user_id = auth.uid() and ativo = true limit 1;
$$;

create or replace function public.admin_listar_documentos()
returns table(id uuid, aluno_id uuid, tipo text, nome_arquivo text[], url text[], status text,
              observacao text, criado_em timestamp with time zone, aluno_nome text)
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_perfil text;
begin
  v_perfil := admin_perfil_atual();
  if v_perfil is null or v_perfil not in ('Administrador', 'Recepção') then
    raise exception 'Acesso negado.' using errcode = '42501';
  end if;

  return query
  select da.id, da.aluno_id, da.tipo, da.nome_arquivo, da.url,
         da.status, da.observacao, da.criado_em,
         coalesce(al.nome_completo, 'Aluno não encontrado') as aluno_nome
  from documentos_aluno da
  left join alunos al on al.id = da.aluno_id
  order by da.criado_em desc;
end;
$function$;

create or replace function public.admin_atualizar_documento(
  p_documento_id uuid, p_status text, p_observacao text, p_validade date default null)
returns void
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_perfil text;
  v_aluno_id uuid;
  v_tipo text;
  v_campo text;
begin
  v_perfil := admin_perfil_atual();
  if v_perfil is null or v_perfil not in ('Administrador', 'Recepção') then
    raise exception 'Acesso negado.' using errcode = '42501';
  end if;

  if p_status not in ('aprovado', 'rejeitado') then
    raise exception 'Status inválido: %', p_status;
  end if;

  select da.aluno_id, da.tipo into v_aluno_id, v_tipo
  from documentos_aluno da where da.id = p_documento_id;

  if v_aluno_id is null then
    raise exception 'Documento não encontrado';
  end if;

  update documentos_aluno da set status = p_status, observacao = p_observacao
  where da.id = p_documento_id;

  if p_status = 'aprovado' then
    if p_validade is null then
      raise exception 'Validade é obrigatória para aprovar';
    end if;

    v_campo := case v_tipo when 'par_q' then 'parq_validade' when 'atestado' then 'atestado_validade' else null end;
    if v_campo is null then
      raise exception 'Tipo de documento desconhecido: %', v_tipo;
    end if;

    execute format('update alunos set %I = $1 where id = $2', v_campo) using p_validade, v_aluno_id;
  end if;
end;
$function$;

create or replace function public.portal_cancelar_documento(p_aluno_id uuid, p_documento_id uuid)
returns table(url text[])
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_aluno_id uuid;
  v_urls text[];
begin
  select alunos.id into v_aluno_id from alunos where auth_user_id = auth.uid();
  if v_aluno_id is null or v_aluno_id != p_aluno_id then
    raise exception 'Acesso negado' using errcode = '42501';
  end if;

  select documentos_aluno.url into v_urls from documentos_aluno
  where id = p_documento_id and aluno_id = p_aluno_id and status = 'pendente';

  if v_urls is null then
    raise exception 'Documento não encontrado ou não pode ser cancelado.';
  end if;

  delete from documentos_aluno where id = p_documento_id and aluno_id = p_aluno_id and status = 'pendente';

  return query select v_urls;
end;
$function$;

create or replace function public.portal_dados_inicio(p_aluno_id uuid)
returns table(id uuid, nome_completo text, modalidade text, turma text,
              atestado_validade date, parq_validade date, ativo boolean)
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_aluno_id uuid;
begin
  select alunos.id into v_aluno_id from alunos where auth_user_id = auth.uid();
  if v_aluno_id is null or v_aluno_id != p_aluno_id then
    raise exception 'Acesso negado' using errcode = '42501';
  end if;

  return query
  select alunos.id, alunos.nome_completo, alunos.modalidade, alunos.turma,
         alunos.atestado_validade, alunos.parq_validade, alunos.ativo
  from alunos where alunos.id = p_aluno_id;
end;
$function$;

create or replace function public.portal_documentos_aluno(p_aluno_id uuid)
returns table(id uuid, tipo text, status text, nome_arquivo text[], url text[],
              observacao text, criado_em timestamp with time zone)
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_aluno_id uuid;
begin
  select alunos.id into v_aluno_id from alunos where auth_user_id = auth.uid();
  if v_aluno_id is null or v_aluno_id != p_aluno_id then
    raise exception 'Acesso negado' using errcode = '42501';
  end if;

  return query
  select documentos_aluno.id, documentos_aluno.tipo, documentos_aluno.status,
         documentos_aluno.nome_arquivo, documentos_aluno.url, documentos_aluno.observacao,
         documentos_aluno.criado_em
  from documentos_aluno
  where documentos_aluno.aluno_id = p_aluno_id
  order by documentos_aluno.criado_em desc;
end;
$function$;

create or replace function public.portal_meus_dados(p_aluno_id uuid)
returns table(nome_completo text, nascimento date, idade integer, modalidade text, turma text,
              responsavel text, nome_pai text, nome_mae text, telefone text, telefone_fixo text,
              whatsapp text, email text, cpf text, endereco text, complemento text, bairro text,
              cep text, criado_em timestamp with time zone, ativo boolean)
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_aluno_id uuid;
begin
  select alunos.id into v_aluno_id from alunos where auth_user_id = auth.uid();
  if v_aluno_id is null or v_aluno_id != p_aluno_id then
    raise exception 'Acesso negado' using errcode = '42501';
  end if;

  return query
  select alunos.nome_completo, alunos.nascimento, alunos.idade, alunos.modalidade, alunos.turma,
         alunos.responsavel, alunos.nome_pai, alunos.nome_mae, alunos.telefone, alunos.telefone_fixo,
         alunos.whatsapp, alunos.email, alunos.cpf, alunos.endereco, alunos.complemento,
         alunos.bairro, alunos.cep, alunos.criado_em, alunos.ativo
  from alunos where alunos.id = p_aluno_id;
end;
$function$;

create or replace function public.portal_presencas_mes(p_aluno_id uuid, p_inicio date, p_fim date)
returns table(id uuid, data date, status text)
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_aluno_id uuid;
begin
  select alunos.id into v_aluno_id from alunos where auth_user_id = auth.uid();
  if v_aluno_id is null or v_aluno_id != p_aluno_id then
    raise exception 'Acesso negado' using errcode = '42501';
  end if;

  return query
  select presencas.id, presencas.data, presencas.status from presencas
  where presencas.aluno_id = p_aluno_id and presencas.data >= p_inicio and presencas.data <= p_fim
  order by presencas.data desc;
end;
$function$;

create or replace function public.portal_turma_atual(p_aluno_id uuid)
returns table(nome text, modalidade text, dia_semana text, horario_inicio time without time zone,
              horario_fim time without time zone, professor text)
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_aluno_id uuid;
begin
  select alunos.id into v_aluno_id from alunos where auth_user_id = auth.uid();
  if v_aluno_id is null or v_aluno_id != p_aluno_id then
    raise exception 'Acesso negado' using errcode = '42501';
  end if;

  return query
  select t.nome, t.modalidade, t.dia_semana, t.horario_inicio, t.horario_fim, t.professor
  from alunos_turmas at
  join turmas t on t.id = at.turma_id
  where at.aluno_id = p_aluno_id and at.ativo = true
  limit 1;
end;
$function$;

-- --------------------------------------------------------------- policies
do $$
declare
  p record;
begin
  for p in
    select * from (values
      -- (tabela, nome, comando, using, with check)
      ('alunos', 'alunos exclusao admin', 'delete', 'eh_admin()', null),
      ('alunos', 'alunos insercao admin recepcao', 'insert', null, 'meu_perfil() = any (array[''Administrador'',''Recepção''])'),
      ('alunos', 'alunos leitura equipe', 'select', 'meu_perfil() = any (array[''Administrador'',''Recepção'',''Professor''])', null),
      ('alunos', 'alunos atualizacao admin recepcao', 'update', 'meu_perfil() = any (array[''Administrador'',''Recepção''])', 'meu_perfil() = any (array[''Administrador'',''Recepção''])'),
      ('alunos_turmas', 'alunos_turmas exclusao admin', 'delete', 'eh_admin()', null),
      ('alunos_turmas', 'alunos_turmas insercao admin recepcao', 'insert', null, 'meu_perfil() = any (array[''Administrador'',''Recepção''])'),
      ('alunos_turmas', 'alunos_turmas leitura autenticados', 'select', 'meu_perfil() = any (array[''Administrador'',''Recepção'',''Professor''])', null),
      ('alunos_turmas', 'alunos_turmas atualizacao admin recepcao', 'update', 'meu_perfil() = any (array[''Administrador'',''Recepção''])', 'meu_perfil() = any (array[''Administrador'',''Recepção''])'),
      ('avisos', 'avisos exclusao admin', 'delete', 'eh_admin()', null),
      ('avisos', 'avisos insercao admin recepcao', 'insert', null, 'meu_perfil() = any (array[''Administrador'',''Recepção''])'),
      ('avisos', 'avisos leitura autenticados', 'select', 'meu_perfil() = any (array[''Administrador'',''Recepção''])', null),
      ('avisos', 'avisos leitura publica', 'select', 'ativo = true and publico = true', null),
      ('avisos', 'avisos atualizacao admin recepcao', 'update', 'meu_perfil() = any (array[''Administrador'',''Recepção''])', 'meu_perfil() = any (array[''Administrador'',''Recepção''])'),
      ('chamadas', 'chamadas exclusao admin', 'delete', 'eh_admin()', null),
      ('chamadas', 'chamadas insercao equipe', 'insert', null, 'meu_perfil() = any (array[''Administrador'',''Recepção'',''Professor''])'),
      ('chamadas', 'chamadas leitura equipe', 'select', 'meu_perfil() = any (array[''Administrador'',''Recepção'',''Professor''])', null),
      ('chamadas', 'chamadas atualizacao equipe', 'update', 'meu_perfil() = any (array[''Administrador'',''Recepção'',''Professor''])', 'meu_perfil() = any (array[''Administrador'',''Recepção'',''Professor''])'),
      ('documentos_aluno', 'aluno ve proprios documentos', 'select', 'aluno_id = auth.uid()', null),
      ('documentos_aluno', 'documentos atualizacao equipe', 'update', 'meu_perfil() = any (array[''Administrador'',''Recepção''])', 'meu_perfil() = any (array[''Administrador'',''Recepção''])'),
      ('lista_espera', 'pre_cadastros exclusao admin', 'delete', 'eh_admin()', null),
      ('lista_espera', 'pre_cadastros leitura equipe', 'select', 'meu_perfil() = any (array[''Administrador'',''Recepção'',''Professor''])', null),
      ('lista_espera', 'pre_cadastros atualizacao admin recepcao', 'update', 'meu_perfil() = any (array[''Administrador'',''Recepção''])', 'meu_perfil() = any (array[''Administrador'',''Recepção''])'),
      ('lista_espera', 'pre_cadastros insercao publica', 'insert', null, 'false'),
      ('ocorrencias_alunos', 'ocorrencias exclusao admin recepcao', 'delete', 'meu_perfil() = any (array[''Administrador'',''Recepção''])', null),
      ('ocorrencias_alunos', 'ocorrencias insercao admin recepcao', 'insert', null, 'meu_perfil() = any (array[''Administrador'',''Recepção''])'),
      ('ocorrencias_alunos', 'ocorrencias leitura equipe', 'select', 'meu_perfil() = any (array[''Administrador'',''Recepção''])', null),
      ('perfis', 'perfis insercao admin', 'insert', null, 'eh_admin()'),
      ('perfis', 'admin pode ver perfis', 'select', 'eh_admin()', null),
      ('perfis', 'usuario pode ver o proprio perfil', 'select', 'user_id = auth.uid()', null),
      ('perfis', 'perfis atualizacao admin', 'update', 'eh_admin()', 'eh_admin()'),
      ('presencas', 'presencas exclusao admin', 'delete', 'eh_admin()', null),
      ('presencas', 'presencas insercao equipe', 'insert', null, 'meu_perfil() = any (array[''Administrador'',''Recepção'',''Professor''])'),
      ('presencas', 'presencas leitura autenticados', 'select', 'meu_perfil() = any (array[''Administrador'',''Recepção'',''Professor''])', null),
      ('presencas', 'presencas atualizacao equipe', 'update', 'meu_perfil() = any (array[''Administrador'',''Recepção'',''Professor''])', 'meu_perfil() = any (array[''Administrador'',''Recepção'',''Professor''])'),
      ('turmas', 'turmas exclusao admin', 'delete', 'eh_admin()', null),
      ('turmas', 'turmas insercao admin recepcao', 'insert', null, 'meu_perfil() = any (array[''Administrador'',''Recepção''])'),
      ('turmas', 'turmas leitura autenticados', 'select', 'meu_perfil() = any (array[''Administrador'',''Recepção'',''Professor''])', null),
      ('turmas', 'turmas atualizacao admin recepcao', 'update', 'meu_perfil() = any (array[''Administrador'',''Recepção''])', 'meu_perfil() = any (array[''Administrador'',''Recepção''])')
    ) as t(tabela, nome, cmd, usando, checando)
  loop
    if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = p.tabela and policyname = p.nome) then
      execute format('create policy %I on public.%I for %s %s %s',
        p.nome, p.tabela, p.cmd,
        case when p.usando is not null then 'using (' || p.usando || ')' else '' end,
        case when p.checando is not null then 'with check (' || p.checando || ')' else '' end);
    end if;
  end loop;
end;
$$;

-- --------------------------------------------------------------- storage
insert into storage.buckets (id, name, public)
values ('documentos-aluno', 'documentos-aluno', false)
on conflict (id) do nothing;

-- Marcadores das policies antigas de storage (eram abertas a anon). A
-- migração 20260726010322 as remove; aqui ficam fechadas.
do $$
declare
  nome text;
begin
  foreach nome in array array['portal_select_documentos_aluno', 'leitura documentos equipe',
                              'upload documentos aluno', 'portal_delete_documentos_aluno']
  loop
    if not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = nome) then
      execute format('create policy %I on storage.objects for select using (false)', nome);
    end if;
  end loop;
end;
$$;
