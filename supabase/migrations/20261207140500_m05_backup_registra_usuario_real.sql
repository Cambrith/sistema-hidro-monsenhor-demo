-- Auditoria de segurança 2026-12-07 — M-05.
--
-- diagnostico_registrar_backup aceitava `p_gerado_por` em texto livre e a
-- policy de INSERT deixava o Administrador gravar direto em backups_log —
-- o registro de quem exportou dados pessoais podia ser forjado. Agora o
-- autor vem de auth.uid() (nome em perfis + id) e a escrita é só pela RPC.
-- O parâmetro p_gerado_por continua na assinatura para não quebrar o
-- cliente, mas é ignorado.

drop policy if exists "backups_log insercao admin" on public.backups_log;

create or replace function public.diagnostico_registrar_backup(p_tipo text, p_tabelas text[], p_gerado_por text default null)
returns table (id uuid, tipo text, tabelas text[], gerado_por text, criado_em timestamptz)
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_perfil text;
  v_autor text;
begin
  v_perfil := admin_perfil_atual();
  if v_perfil is null or v_perfil <> 'Administrador' then
    raise exception 'Acesso negado.' using errcode = '42501';
  end if;

  select format('%s (%s)', p.nome, auth.uid()) into v_autor
  from perfis p where p.user_id = auth.uid();

  return query
  insert into backups_log as bl (tipo, tabelas, gerado_por)
  values (left(p_tipo, 50), p_tabelas, coalesce(v_autor, auth.uid()::text))
  returning bl.id, bl.tipo, bl.tabelas, bl.gerado_por, bl.criado_em;
end;
$function$;
