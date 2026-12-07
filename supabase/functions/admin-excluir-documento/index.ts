import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { respostaJson, respostaPreflight } from "../_shared/cors.ts";
import { UUID } from "../_shared/validacao.ts";

// Exclui um documento (aprovado, rejeitado ou pendente) a pedido da equipe,
// apagando a linha em documentos_aluno (e zerando a validade no cadastro do
// aluno, se o documento estava aprovado -- ver admin_excluir_documento) E o
// arquivo real no storage na mesma chamada.
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return respostaPreflight(req);
  const resposta = (body: unknown, status = 200) => respostaJson(req, body, status);

  try {
    const authHeader = req.headers.get("Authorization");
    if (!authHeader) return resposta({ ok: false, erro: "Não autenticado" }, 401);

    const body = await req.json();
    const p_documento_id = body?.p_documento_id;
    if (!UUID.test(String(p_documento_id ?? ""))) {
      return resposta({ ok: false, erro: "Dados incompletos" });
    }

    // Cliente com o JWT de quem chamou -- reaproveita a checagem de perfil
    // (só Administrador) que já existe dentro de admin_excluir_documento.
    const supabaseComoAdmin = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_ANON_KEY")!,
      { global: { headers: { Authorization: authHeader } } },
    );

    const { data, error } = await supabaseComoAdmin.rpc("admin_excluir_documento", {
      p_documento_id,
    });

    if (error) {
      return resposta({ ok: false, erro: error.message });
    }

    const urls: string[] = data?.[0]?.url ?? [];

    if (urls.length > 0) {
      const supabaseAdmin = createClient(
        Deno.env.get("SUPABASE_URL")!,
        Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      );
      const { error: erroStorage } = await supabaseAdmin.storage
        .from("documentos-aluno")
        .remove(urls);

      if (erroStorage) {
        console.error("Falha ao remover arquivo do storage:", erroStorage);
        return resposta({ ok: true, avisoStorage: "Excluído, mas houve falha ao remover o arquivo." });
      }
    }

    return resposta({ ok: true });
  } catch (erro) {
    console.error(erro);
    return resposta({ ok: false, erro: "Erro interno" }, 500);
  }
});
