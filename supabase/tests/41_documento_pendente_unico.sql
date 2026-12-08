-- Um só envio pendente por aluno e tipo (auditoria 2026-12-08, Etapa 4).
-- A checagem de portal_enviar_documento lia e depois inseria: dois envios
-- simultâneos passavam. Agora há índice único parcial (vale mesmo fora da
-- RPC) e um advisory lock por aluno dentro dela. Dados fictícios.

\set ON_ERROR_STOP on

begin;

insert into public.alunos (id, nome_completo, nascimento, idade, modalidade, whatsapp, cpf) values
  ('41000000-0000-0000-0000-000000000001', 'Aluno Ficticio Quarenta e Um', '2013-01-01', 13, 'Natação', '000', '410.000.000-01');

do $$ begin
  insert into public.documentos_aluno (aluno_id, tipo, nome_arquivo, url, status)
  values ('41000000-0000-0000-0000-000000000001', 'atestado', array['a.pdf'], array['x/a.pdf'], 'pendente');

  -- Outro tipo e documentos não pendentes continuam livres.
  insert into public.documentos_aluno (aluno_id, tipo, nome_arquivo, url, status) values
    ('41000000-0000-0000-0000-000000000001', 'par_q', array['b.pdf'], array['x/b.pdf'], 'pendente'),
    ('41000000-0000-0000-0000-000000000001', 'atestado', array['c.pdf'], array['x/c.pdf'], 'aprovado'),
    ('41000000-0000-0000-0000-000000000001', 'atestado', array['d.pdf'], array['x/d.pdf'], 'aprovado'),
    ('41000000-0000-0000-0000-000000000001', 'atestado', array['e.pdf'], array['x/e.pdf'], 'rejeitado');

  begin
    insert into public.documentos_aluno (aluno_id, tipo, nome_arquivo, url, status)
    values ('41000000-0000-0000-0000-000000000001', 'atestado', array['f.pdf'], array['x/f.pdf'], 'pendente');
    raise exception 'FALHA: segundo envio pendente do mesmo tipo foi aceito';
  exception when unique_violation then null;
  end;

  if position('pg_advisory_xact_lock' in pg_get_functiondef('public.portal_enviar_documento(uuid,text,text[],text[],boolean)'::regprocedure)) = 0 then
    raise exception 'FALHA: portal_enviar_documento sem advisory lock por aluno';
  end if;
end $$;

rollback;

select 'documento_pendente_unico: todos os testes passaram' as resultado;
