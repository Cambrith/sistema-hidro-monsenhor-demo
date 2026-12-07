import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { respostaJson, respostaPreflight } from "../_shared/cors.ts";
import { UUID } from "../_shared/validacao.ts";

// Cancela um envio de documento ainda pendente do próprio aluno, apagando
// a linha em documentos_aluno E o arquivo real no storage na mesma chamada
// -- antes isso era dois passos separados feitos pelo navegador do aluno
// (RPC + storage.remove()), e uma queda de conexão entre os dois deixava
// arquivo órfão no bucket.
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return respostaPreflight(req);
  const resposta = (body: unknown, status = 200) => respostaJson(req, body, status);

  try {
    const authHeader = req.headers.get("Authorization");
    if (!authHeader) return resposta({ ok: false, erro: "Não autenticado" }, 401);

    const body = await req.json();
    const p_aluno_id = body?.p_aluno_id;
    const p_documento_id = body?.p_documento_id;
    if (!UUID.test(String(p_aluno_id ?? "")) || !UUID.test(String(p_documento_id ?? ""))) {
      return resposta({ ok: false, erro: "Dados incompletos" });
    }

    // Cliente com o JWT do próprio aluno -- reaproveita a validação de dono
    // e status ('pendente') que já existe na RPC portal_cancelar_documento.
    const supabaseComoAluno = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_ANON_KEY")!,
      { global: { headers: { Authorization: authHeader } } },
    );

    const { data, error } = await supabaseComoAluno.rpc("portal_cancelar_documento", {
      p_aluno_id,
      p_documento_id,
    });

    if (error) {
      return resposta({ ok: false, erro: error.message });
    }

    // Defesa em profundidade: a remoção abaixo usa service role, então só
    // aceitamos caminhos dentro da pasta do próprio aluno, sem "..".
    const prefixo = `${p_aluno_id}/`;
    const urls: string[] = ((data?.[0]?.url ?? []) as unknown[]).filter(
      (u): u is string => typeof u === "string" && u.startsWith(prefixo) && !u.includes(".."),
    );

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
        // A linha já foi apagada -- não desfazemos isso; arquivo órfão é
        // recuperável depois, e a política de leitura por dono já impede
        // qualquer exposição dele nesse meio-tempo.
        return resposta({ ok: true, avisoStorage: "Cancelado, mas houve falha ao remover o arquivo." });
      }
    }

    return resposta({ ok: true });
  } catch (erro) {
    console.error(erro);
    return resposta({ ok: false, erro: "Erro interno" }, 500);
  }
});
