import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { respostaJson, respostaPreflight } from "../_shared/cors.ts";

const supabaseAdmin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

// Só retorna BOOLEANOS (setado ou não) — nunca o valor do secret. Usado pela
// aba "Aplicação/Deploy" do Diagnóstico do Sistema, porque secrets de Edge
// Function não são visíveis pro cliente (nem deveriam ser).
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

    if (!perfil || perfil.perfil !== "Administrador") {
      return resposta({ ok: false, erro: "Acesso negado" }, 403);
    }

    return resposta({
      ok: true,
      secrets: {
        VAPID_PUBLIC_KEY: !!Deno.env.get("VAPID_PUBLIC_KEY"),
        VAPID_PRIVATE_KEY: !!Deno.env.get("VAPID_PRIVATE_KEY"),
        VAPID_SUBJECT: !!Deno.env.get("VAPID_SUBJECT"),
      },
    });
  } catch (erro) {
    console.error(erro);
    return resposta({ ok: false, erro: "Erro interno" }, 500);
  }
});
