import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { respostaJson, respostaPreflight } from "../_shared/cors.ts";
import { UUID } from "../_shared/validacao.ts";

// Exclui um aluno E os documentos dele no storage (documentos_aluno cai
// sozinho via ON DELETE CASCADE, mas o cascade nunca tocaria no storage --
// era exatamente isso que deixava arquivo órfão pra trás).
//
// Ordem é proposital, em duas partes:
// 1) Confere Administrador ANTES de tocar em qualquer coisa -- sem isso,
//    a remoção via service role (que ignora RLS) rodaria pra qualquer
//    chamador autenticado, mesmo que o DELETE da linha fosse falhar depois
//    por falta de permissão.
// 2) Apaga a linha do aluno PRIMEIRO, storage depois: se a limpeza do
//    storage falhar, o resultado é um arquivo órfão (recuperável depois).
//    Se fosse na ordem inversa, uma falha no DELETE da linha depois de já
//    ter apagado os documentos destruiria dado de um aluno que continua
//    cadastrado -- irreversível por engano.
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return respostaPreflight(req);
  const resposta = (body: unknown, status = 200) => respostaJson(req, body, status);

  try {
    const authHeader = req.headers.get("Authorization");
    if (!authHeader) return resposta({ ok: false, erro: "Não autenticado" }, 401);

    const body = await req.json();
    const p_aluno_id = body?.p_aluno_id;
    if (!UUID.test(String(p_aluno_id ?? ""))) {
      return resposta({ ok: false, erro: "Dados incompletos" });
    }

    const supabaseComoChamador = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_ANON_KEY")!,
      { global: { headers: { Authorization: authHeader } } },
    );

    const { data: perfilAtual, error: erroPerfil } = await supabaseComoChamador.rpc(
      "admin_perfil_atual",
    );
    if (erroPerfil || perfilAtual !== "Administrador") {
      return resposta({ ok: false, erro: "Acesso negado." }, 403);
    }

    const { data: removidos, error: erroDelete } = await supabaseComoChamador
      .from("alunos")
      .delete()
      .eq("id", p_aluno_id)
      .select("id");

    if (erroDelete) {
      return resposta({ ok: false, erro: erroDelete.message });
    }
    // Sem linha apagada (id inexistente ou RLS negou), não mexe no storage.
    if (!removidos || removidos.length === 0) {
      return resposta({ ok: false, erro: "Aluno não encontrado." }, 404);
    }

    const supabaseAdmin = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    const { data: arquivos, error: erroListagem } = await supabaseAdmin.storage
      .from("documentos-aluno")
      .list(p_aluno_id, { limit: 1000 });

    if (erroListagem) {
      console.error("Falha ao listar documentos do aluno excluído:", erroListagem);
      return resposta({
        ok: true,
        avisoStorage: "Aluno excluído, mas não foi possível verificar documentos no storage.",
      });
    }

    if (arquivos && arquivos.length > 0) {
      const caminhos = arquivos.map((a) => `${p_aluno_id}/${a.name}`);
      const { error: erroRemocao } = await supabaseAdmin.storage
        .from("documentos-aluno")
        .remove(caminhos);

      if (erroRemocao) {
        console.error("Falha ao remover documentos do aluno excluído:", erroRemocao);
        return resposta({
          ok: true,
          avisoStorage: "Aluno excluído, mas houve falha ao remover os documentos do storage.",
        });
      }
    }

    return resposta({ ok: true });
  } catch (erro) {
    console.error(erro);
    return resposta({ ok: false, erro: "Erro interno" }, 500);
  }
});
