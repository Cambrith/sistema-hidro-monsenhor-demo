import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { respostaJson, respostaPreflight } from "../_shared/cors.ts";
import webpush from "npm:web-push@3.6.7";
import { lerAvisoId } from "./logica.ts";

const supabaseAdmin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

function textoSimples(html: string, limite = 160): string {
  const texto = html.replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim();
  return texto.length > limite ? `${texto.slice(0, limite - 1)}…` : texto;
}

// Chamada pelo painel admin logo após salvar um aviso marcado como "urgente"
// (ver painel.avisos-admin.tsx). Só dispara push de verdade nesse caso — todo
// o resto do fluxo de avisos fica só na camada visual/toast do portal.
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return respostaPreflight(req);
  const resposta = (body: unknown, status = 200) => respostaJson(req, body, status);

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const jwt = authHeader.replace("Bearer ", "");
    const { data: userData, error: erroUser } = await supabaseAdmin.auth.getUser(jwt);
    if (erroUser || !userData.user) {
      return resposta({ ok: false, erro: "Não autenticado" }, 401);
    }

    const { data: perfil } = await supabaseAdmin
      .from("perfis")
      .select("perfil")
      .eq("user_id", userData.user.id)
      .eq("ativo", true)
      .maybeSingle();

    if (!perfil || !["Administrador", "Recepção"].includes(perfil.perfil)) {
      return resposta({ ok: false, erro: "Acesso negado" }, 403);
    }

    const aviso_id = lerAvisoId(await req.json());
    if (!aviso_id) return resposta({ ok: false, erro: "aviso_id inválido" }, 400);

    const { data: aviso, error: erroAviso } = await supabaseAdmin
      .from("avisos")
      .select("id, titulo, mensagem, resumo, urgente, ativo, visivel_portal, turma_id")
      .eq("id", aviso_id)
      .maybeSingle();

    if (erroAviso || !aviso) return resposta({ ok: false, erro: "Aviso não encontrado" }, 404);
    if (!aviso.urgente || !aviso.ativo || !aviso.visivel_portal) {
      return resposta({ ok: true, enviados: 0, info: "Aviso não é urgente/visível no portal — nada enviado." });
    }

    let alunoIds: string[] | null = null;
    if (aviso.turma_id) {
      const { data: vinculos } = await supabaseAdmin
        .from("alunos_turmas")
        .select("aluno_id")
        .eq("turma_id", aviso.turma_id)
        .eq("ativo", true);
      alunoIds = (vinculos ?? []).map((v) => v.aluno_id);
    }

    let query = supabaseAdmin
      .from("push_subscriptions")
      .select("id, aluno_id, endpoint, p256dh, auth_key");
    if (alunoIds) query = query.in("aluno_id", alunoIds);
    const { data: inscricoes, error: erroInscricoes } = await query;

    if (erroInscricoes) return resposta({ ok: false, erro: "Falha ao buscar inscrições" }, 500);
    if (!inscricoes || inscricoes.length === 0) {
      return resposta({ ok: true, enviados: 0, info: "Nenhum aluno inscrito em push pra este alvo." });
    }

    webpush.setVapidDetails(
      Deno.env.get("VAPID_SUBJECT")!,
      Deno.env.get("VAPID_PUBLIC_KEY")!,
      Deno.env.get("VAPID_PRIVATE_KEY")!,
    );

    const payload = JSON.stringify({
      titulo: aviso.titulo,
      corpo: aviso.resumo?.trim() || textoSimples(aviso.mensagem),
      url: "/portal/avisos",
    });

    let enviados = 0;
    let falhas = 0;

    await Promise.all(
      inscricoes.map(async (inscricao) => {
        try {
          await webpush.sendNotification(
            {
              endpoint: inscricao.endpoint,
              keys: { p256dh: inscricao.p256dh, auth: inscricao.auth_key },
            },
            payload,
          );
          enviados++;
        } catch (erro) {
          falhas++;
          const statusCode = (erro as { statusCode?: number })?.statusCode;
          if (statusCode === 404 || statusCode === 410) {
            await supabaseAdmin.from("push_subscriptions").delete().eq("id", inscricao.id);
          }
        }
      }),
    );

    return resposta({ ok: true, enviados, falhas, total: inscricoes.length });
  } catch (erro) {
    console.error(erro);
    return resposta({ ok: false, erro: "Erro interno" }, 500);
  }
});
