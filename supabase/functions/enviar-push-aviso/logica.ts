import { UUID } from "../_shared/validacao.ts";

// Lê o aviso_id do corpo da requisição; só aceita UUID.
export function lerAvisoId(body: unknown): string | null {
  const avisoId = (body as { aviso_id?: unknown } | null)?.aviso_id;
  return typeof avisoId === "string" && UUID.test(avisoId) ? avisoId : null;
}
