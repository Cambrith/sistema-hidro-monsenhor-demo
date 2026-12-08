import type { SupabaseClient } from "@supabase/supabase-js";
import {
  BYTES_ASSINATURA,
  detectarTipoArquivo,
  EXTENSAO,
  MIME,
  type TipoArquivo,
} from "../../supabase/functions/_shared/assinatura-arquivo.ts";

export type ArquivoIdentificado = { tipo: TipoArquivo; extensao: string; mime: string };

export const MENSAGEM_ARQUIVO_INVALIDO = "O arquivo não é um PDF, JPG ou PNG válido.";

// Lê os primeiros bytes do arquivo escolhido e devolve o tipo real (PDF, PNG
// ou JPEG), com a extensão e o Content-Type a usar no envio; null se o
// conteúdo não for nenhum deles (ex.: HTML renomeado para .pdf). O servidor
// confere de novo (Edge Function verificar-arquivo-documento).
export async function identificarArquivoDocumento(
  arquivo: Blob,
): Promise<ArquivoIdentificado | null> {
  const inicio = new Uint8Array(await arquivo.slice(0, BYTES_ASSINATURA).arrayBuffer());
  const tipo = detectarTipoArquivo(inicio);
  return tipo ? { tipo, extensao: EXTENSAO[tipo], mime: MIME[tipo] } : null;
}

// Pede à Edge Function verificar-arquivo-documento que confira os magic
// bytes dos arquivos já enviados ao bucket; sem isso as RPCs de registro
// recusam o documento. Lança MENSAGEM_ARQUIVO_INVALIDO quando o conteúdo
// não bate (a função também apaga o arquivo recém-enviado).
export async function verificarArquivosNoServidor(
  cliente: SupabaseClient,
  caminhos: string[],
): Promise<void> {
  const { data, error } = await cliente.functions.invoke("verificar-arquivo-documento", {
    body: { caminhos },
  });
  if (!error && (data as { ok?: boolean } | null)?.ok) return;
  const status = (error as { context?: { status?: number } } | null)?.context?.status;
  throw new Error(status === 422 ? MENSAGEM_ARQUIVO_INVALIDO : "Falha ao verificar o arquivo.");
}
