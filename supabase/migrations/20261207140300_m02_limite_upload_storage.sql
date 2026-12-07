-- Auditoria de segurança 2026-12-07 — M-02.
--
-- O limite de 5 envios/24h existia só dentro de portal_enviar_documento.
-- O upload para o bucket é feito antes, direto pela API do Storage, e não
-- tinha limite de quantidade: um aluno podia encher a cota do projeto com
-- arquivos de 5 MB sem nunca chamar a RPC. Agora a policy de INSERT do
-- aluno limita a 10 arquivos por 24h (5 envios x até 2 arquivos).

create or replace function public.aluno_uploads_ultimas_24h()
returns integer
language sql
stable
security definer
set search_path to 'public'
as $function$
  select count(*)::int
  from storage.objects o
  where o.bucket_id = 'documentos-aluno'
    and (storage.foldername(o.name))[1] = public.meu_aluno_id()::text
    and o.created_at > now() - interval '24 hours';
$function$;

revoke execute on function public.aluno_uploads_ultimas_24h() from public, anon;
grant execute on function public.aluno_uploads_ultimas_24h() to authenticated;

alter policy "aluno envia proprios documentos storage" on storage.objects
  with check (
    bucket_id = 'documentos-aluno'
    and (storage.foldername(name))[1] = public.meu_aluno_id()::text
    and public.aluno_uploads_ultimas_24h() < 10
  );
