-- Auditoria de segurança 2026-12-07 — B-02.
--
-- `on conflict (endpoint) do update set aluno_id = excluded.aluno_id`
-- transferia para o chamador a inscrição de push de outro aluno, bastando
-- conhecer o endpoint. Agora o conflito só atualiza as chaves quando o
-- endpoint já pertence ao mesmo aluno.

create or replace function public.portal_push_subscribir(
  p_aluno_id uuid, p_endpoint text, p_p256dh text, p_auth text
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_aluno_id uuid;
begin
  select alunos.id into v_aluno_id from alunos where auth_user_id = auth.uid();
  if v_aluno_id is null or v_aluno_id != p_aluno_id then
    raise exception 'Acesso negado' using errcode = '42501';
  end if;

  if p_endpoint is null or p_endpoint !~ '^https://' or length(p_endpoint) > 1000 then
    raise exception 'Inscrição inválida.' using errcode = '22023';
  end if;

  insert into push_subscriptions as ps (aluno_id, endpoint, p256dh, auth_key)
  values (p_aluno_id, p_endpoint, p_p256dh, p_auth)
  on conflict (endpoint) do update
    set p256dh = excluded.p256dh, auth_key = excluded.auth_key
    where ps.aluno_id = excluded.aluno_id;
end;
$$;
