// Magic bytes dos tipos aceitos como documento do aluno (auditoria
// 2026-12-08, Etapa 8). Usado pela Edge Function verificar-arquivo-documento
// e pelo navegador (src/utilitarios/arquivo-documento.ts): o tipo vem do
// conteúdo, nunca do nome do arquivo nem do Content-Type declarado.

export type TipoArquivo = "pdf" | "png" | "jpeg";

export const EXTENSAO: Record<TipoArquivo, string> = { pdf: "pdf", png: "png", jpeg: "jpg" };
export const MIME: Record<TipoArquivo, string> = {
  pdf: "application/pdf",
  png: "image/png",
  jpeg: "image/jpeg",
};

// Extensões de nome de arquivo aceitas para cada tipo.
export const EXTENSOES_ACEITAS: Record<TipoArquivo, string[]> = {
  pdf: ["pdf"],
  png: ["png"],
  jpeg: ["jpg", "jpeg"],
};

const ASSINATURAS: [TipoArquivo, number[]][] = [
  ["pdf", [0x25, 0x50, 0x44, 0x46, 0x2d]], // %PDF-
  ["png", [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]],
  ["jpeg", [0xff, 0xd8, 0xff]],
];

// Quantos bytes iniciais bastam para detectar o tipo.
export const BYTES_ASSINATURA = 8;

export function detectarTipoArquivo(inicio: Uint8Array): TipoArquivo | null {
  for (const [tipo, assinatura] of ASSINATURAS) {
    if (inicio.length >= assinatura.length && assinatura.every((b, i) => inicio[i] === b)) {
      return tipo;
    }
  }
  return null;
}
