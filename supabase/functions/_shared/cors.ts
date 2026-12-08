// CORS restrito às origens do sistema. As funções usam token Bearer (não
// cookie), então isto é defesa em profundidade: impede que outro site chame
// as funções pelo navegador de quem está logado.
//
// Origens extras (ex.: domínio próprio) vão no secret ALLOWED_ORIGINS,
// separadas por vírgula. localhost só é aceito quando a função roda na stack
// local (SUPABASE_URL em http://) ou se estiver listado em ALLOWED_ORIGINS.

// Demonstração ao vivo. Num deploy próprio, troque pelos seus domínios
// (ou use ALLOWED_ORIGINS).
const ORIGENS_FIXAS = new Set<string>([
  "https://sistema-hidro-monsenhor-demo.vercel.app",
]);

const PADROES = [
  // Canais de preview do Firebase Hosting (PRs).
  /^https:\/\/seu-site--[a-z0-9-]+\.web\.app$/,
];

const LOCALHOST = /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/;

function origensExtras(): Set<string> {
  return new Set(
    (Deno.env.get("ALLOWED_ORIGINS") ?? "")
      .split(",")
      .map((o) => o.trim())
      .filter(Boolean),
  );
}

export function origemPermitida(origem: string | null): boolean {
  if (!origem) return false;
  if (ORIGENS_FIXAS.has(origem) || origensExtras().has(origem)) return true;
  if (PADROES.some((p) => p.test(origem))) return true;
  const ambienteLocal = (Deno.env.get("SUPABASE_URL") ?? "").startsWith("http://");
  return ambienteLocal && LOCALHOST.test(origem);
}

export function cabecalhosCors(req: Request): Record<string, string> {
  const origem = req.headers.get("Origin");
  const base: Record<string, string> = {
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    Vary: "Origin",
  };
  if (origemPermitida(origem)) base["Access-Control-Allow-Origin"] = origem!;
  return base;
}

// Preflight: 204 para origem permitida, 403 para as demais.
export function respostaPreflight(req: Request): Response {
  const permitido = origemPermitida(req.headers.get("Origin"));
  return new Response(null, { status: permitido ? 204 : 403, headers: cabecalhosCors(req) });
}

export function respostaJson(req: Request, body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cabecalhosCors(req), "Content-Type": "application/json" },
  });
}
