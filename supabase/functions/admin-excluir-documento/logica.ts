import { respostaJson, respostaPreflight } from "../_shared/cors.ts";
import { UUID } from "../_shared/validacao.ts";

// Lógica da Edge Function admin-excluir-documento, separada do Deno.serve
// para rodar nos testes com banco e Storage falsos.

export type RespostaRpc = { data: unknown; error: { code?: string } | null };

export interface DependenciasExcluir {
  // admin_excluir_documento com o JWT de quem chamou (a RPC confere o perfil).
  chamarRpc(authHeader: string, args: { p_documento_id: string }): Promise<RespostaRpc>;
  // Remoção no bucket documentos-aluno com service role.
  removerArquivos(caminhos: string[]): Promise<{ error: unknown }>;
}

// Só caminhos da pasta do aluno, sem "..": a remoção usa service role.
export function caminhosDoAluno(alunoId: unknown, urls: unknown): string[] {
  if (typeof alunoId !== "string" || !UUID.test(alunoId) || !Array.isArray(urls)) return [];
  const prefixo = `${alunoId}/`;
  return urls.filter(
    (u): u is string => typeof u === "string" && u.startsWith(prefixo) && !u.includes(".."),
  );
}

function mensagemDeErro(codigo: string | undefined): string {
  if (codigo === "42501") return "Acesso negado.";
  if (codigo === "P0001") return "Documento não encontrado.";
  return "Não foi possível excluir o documento.";
}

export function criarHandler(deps: DependenciasExcluir) {
  return async (req: Request): Promise<Response> => {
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

      const { data, error } = await deps.chamarRpc(authHeader, { p_documento_id });
      if (error) {
        console.error("admin_excluir_documento falhou:", error.code);
        return resposta({ ok: false, erro: mensagemDeErro(error.code) });
      }

      const linha = (Array.isArray(data) ? data[0] : null) as {
        aluno_id?: unknown;
        url?: unknown;
      } | null;
      const caminhos = caminhosDoAluno(linha?.aluno_id, linha?.url);

      if (caminhos.length > 0) {
        const { error: erroStorage } = await deps.removerArquivos(caminhos);
        if (erroStorage) {
          console.error("Falha ao remover arquivo do storage:", erroStorage);
          return resposta({
            ok: true,
            avisoStorage: "Excluído, mas houve falha ao remover o arquivo.",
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
