import { respostaJson, respostaPreflight } from "../_shared/cors.ts";
import { UUID } from "../_shared/validacao.ts";

// Lógica da Edge Function portal-cancelar-documento, separada do Deno.serve
// para rodar nos testes com banco e Storage falsos.

export type RespostaRpc = { data: unknown; error: { code?: string } | null };

export interface DependenciasCancelar {
  // portal_cancelar_documento com o JWT do aluno (a RPC confere o dono).
  chamarRpc(
    authHeader: string,
    args: { p_aluno_id: string; p_documento_id: string },
  ): Promise<RespostaRpc>;
  // Remoção no bucket documentos-aluno com service role.
  removerArquivos(caminhos: string[]): Promise<{ error: unknown }>;
}

export function criarHandler(deps: DependenciasCancelar) {
  return async (req: Request): Promise<Response> => {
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

      const { data, error } = await deps.chamarRpc(authHeader, { p_aluno_id, p_documento_id });
      if (error) {
        console.error("portal_cancelar_documento falhou:", error.code);
        if (error.code === "42501") return resposta({ ok: false, erro: "Acesso negado." }, 403);
        if (error.code === "P0001") {
          return resposta({
            ok: false,
            erro: "Documento não encontrado ou não pode ser cancelado.",
          });
        }
        return resposta({ ok: false, erro: "Não foi possível cancelar o envio." });
      }

      // Defesa em profundidade: a remoção abaixo usa service role, então só
      // aceitamos caminhos dentro da pasta do próprio aluno, sem "..".
      const prefixo = `${p_aluno_id}/`;
      const linha = (Array.isArray(data) ? data[0] : null) as { url?: unknown } | null;
      const urlsDoBanco = linha?.url;
      const urls = (Array.isArray(urlsDoBanco) ? urlsDoBanco : []).filter(
        (u): u is string => typeof u === "string" && u.startsWith(prefixo) && !u.includes(".."),
      );

      if (urls.length > 0) {
        const { error: erroStorage } = await deps.removerArquivos(urls);
        if (erroStorage) {
          console.error("Falha ao remover arquivo do storage:", erroStorage);
          // A linha já foi apagada -- não desfazemos isso; arquivo órfão é
          // recuperável depois, e a política de leitura por dono já impede
          // qualquer exposição dele nesse meio-tempo.
          return resposta({
            ok: true,
            avisoStorage: "Cancelado, mas houve falha ao remover o arquivo.",
          });
        }
      }

      return resposta({ ok: true });
    } catch (erro) {
      console.error(erro);
      return resposta({ ok: false, erro: "Erro interno" }, 500);
    }
  };
}
