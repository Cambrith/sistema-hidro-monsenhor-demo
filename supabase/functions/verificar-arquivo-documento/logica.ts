import { respostaJson, respostaPreflight } from "../_shared/cors.ts";
import { detectarTipoArquivo, EXTENSOES_ACEITAS } from "../_shared/assinatura-arquivo.ts";

// Lógica da Edge Function verificar-arquivo-documento (auditoria 2026-12-08,
// Etapa 8), separada do Deno.serve para rodar nos testes com Storage falso.
//
// O navegador envia o arquivo ao bucket e chama esta função com os caminhos.
// Ela baixa cada arquivo COM O JWT DO CHAMADOR (a política do Storage decide
// se ele pode ler), confere os magic bytes e a extensão, e registra o objeto
// em arquivos_verificados. As RPCs portal_enviar_documento e
// admin_registrar_documento só aceitam caminhos registrados. Arquivo com
// conteúdo inválido é recusado e, se acabou de ser enviado, apagado.

export interface DependenciasVerificar {
  agora(): number;
  // id e data de criação do objeto no bucket (service role), ou null.
  infoObjeto(caminho: string): Promise<{ id: string; criadoEm: string } | null>;
  // Primeiros bytes do arquivo lidos com o JWT do chamador, ou null se ele
  // não pode ler (ou o arquivo não existe).
  baixarComoChamador(authHeader: string, caminho: string): Promise<Uint8Array | null>;
  // registrar_arquivo_verificado (service role): só grava se o objeto atual
  // do caminho ainda for objetoId.
  registrarVerificado(caminho: string, tipo: string, objetoId: string): Promise<{ error: unknown }>;
  removerArquivo(caminho: string): Promise<void>;
}

export const MENSAGEM_INVALIDO = "O arquivo não é um PDF, JPG ou PNG válido.";
const MAX_ARQUIVOS = 10;
// Só apaga arquivo inválido enviado há pouco (o envio que acabou de
// falhar); arquivos antigos do bucket nunca são apagados por aqui.
const JANELA_REMOCAO_MS = 60 * 60 * 1000;
const CAMINHO =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/[A-Za-z0-9._-]{1,200}$/i;

function caminhosValidos(valor: unknown): valor is string[] {
  return (
    Array.isArray(valor) &&
    valor.length >= 1 &&
    valor.length <= MAX_ARQUIVOS &&
    valor.every((c) => typeof c === "string" && CAMINHO.test(c) && !c.includes(".."))
  );
}

export function criarHandler(deps: DependenciasVerificar) {
  return async (req: Request): Promise<Response> => {
    if (req.method === "OPTIONS") return respostaPreflight(req);
    const resposta = (body: unknown, status = 200) => respostaJson(req, body, status);

    try {
      const authHeader = req.headers.get("Authorization");
      if (!authHeader) return resposta({ ok: false, erro: "Não autenticado" }, 401);

      const body = await req.json().catch(() => null);
      const caminhos = body?.caminhos;
      if (!caminhosValidos(caminhos)) {
        return resposta({ ok: false, erro: "Dados inválidos" }, 400);
      }

      const validos: { caminho: string; tipo: string; objetoId: string }[] = [];
      const invalidos: { caminho: string; criadoEm: string }[] = [];

      for (const caminho of caminhos) {
        // Foto do objeto ANTES de baixar: o registro só vale se o objeto
        // continuar sendo este (um reenvio no meio do caminho é recusado).
        const info = await deps.infoObjeto(caminho);
        const inicio = info ? await deps.baixarComoChamador(authHeader, caminho) : null;
        if (!info || !inicio) {
          return resposta({ ok: false, erro: "Arquivo não encontrado." }, 403);
        }

        const tipo = detectarTipoArquivo(inicio);
        const extensao = caminho.slice(caminho.lastIndexOf(".") + 1).toLowerCase();
        if (tipo && EXTENSOES_ACEITAS[tipo].includes(extensao)) {
          validos.push({ caminho, tipo, objetoId: info.id });
        } else {
          invalidos.push({ caminho, criadoEm: info.criadoEm });
        }
      }

      if (invalidos.length > 0) {
        for (const { caminho, criadoEm } of invalidos) {
          if (deps.agora() - Date.parse(criadoEm) < JANELA_REMOCAO_MS) {
            await deps.removerArquivo(caminho).catch((e) => console.error("Falha ao remover:", e));
          }
        }
        console.warn("Arquivo com assinatura inválida recusado:", invalidos.length);
        return resposta({ ok: false, erro: MENSAGEM_INVALIDO }, 422);
      }

      for (const v of validos) {
        const { error } = await deps.registrarVerificado(v.caminho, v.tipo, v.objetoId);
        if (error) {
          console.error("registrar_arquivo_verificado falhou:", error);
          return resposta({ ok: false, erro: "Não foi possível verificar o arquivo." }, 409);
        }
      }

      return resposta({ ok: true });
    } catch (erro) {
      console.error(erro);
      return resposta({ ok: false, erro: "Erro interno" }, 500);
    }
  };
}
