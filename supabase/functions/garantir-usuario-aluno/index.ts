import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { criarHandler, type AlunoLogin } from "./logica.ts";

// Liga a lógica do login (logica.ts) ao banco e ao Auth reais.
const supabaseAdmin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

// A chave das tentativas é um HMAC com segredo do servidor (LOGIN_HMAC_SECRET;
// na falta dele, a service role key): um SHA-256 puro do nascimento podia ser
// revertido por força bruta (são poucas datas possíveis) por quem lesse a
// tabela de tentativas.
let chaveHmac: Promise<CryptoKey> | null = null;

function obterChaveHmac(): Promise<CryptoKey> {
  if (!chaveHmac) {
    const segredo = Deno.env.get("LOGIN_HMAC_SECRET") ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    chaveHmac = crypto.subtle.importKey(
      "raw",
      new TextEncoder().encode(segredo),
      { name: "HMAC", hash: "SHA-256" },
      false,
      ["sign"],
    );
  }
  return chaveHmac;
}

async function hmac(texto: string): Promise<string> {
  const assinatura = await crypto.subtle.sign(
    "HMAC",
    await obterChaveHmac(),
    new TextEncoder().encode(texto),
  );
  return Array.from(new Uint8Array(assinatura))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

async function obterEmailDoAluno(
  aluno: AlunoLogin,
): Promise<{ email: string; precisaCriar: boolean }> {
  if (aluno.auth_user_id) {
    const { data, error } = await supabaseAdmin.auth.admin.getUserById(aluno.auth_user_id);
    if (!error && data.user?.email) {
      // aluno_id fica em app_metadata (só o servidor altera); user_metadata
      // pode ser editado pelo próprio usuário e não serve de fonte confiável.
      if (data.user.app_metadata?.aluno_id !== aluno.id) {
        await supabaseAdmin.auth.admin.updateUserById(data.user.id, {
          app_metadata: { ...data.user.app_metadata, aluno_id: aluno.id },
        });
      }
      return { email: data.user.email, precisaCriar: false };
    }
  }
  return { email: `${aluno.id}@alunos.atlas.local`, precisaCriar: true };
}

async function gerarTokenAcesso(aluno: AlunoLogin): Promise<string | null> {
  const { email, precisaCriar } = await obterEmailDoAluno(aluno);

  if (precisaCriar) {
    const { data: novoUsuario, error: erroCriacao } = await supabaseAdmin.auth.admin.createUser({
      email,
      password: crypto.randomUUID(),
      email_confirm: true,
      app_metadata: { aluno_id: aluno.id },
      user_metadata: { aluno_id: aluno.id, nome: aluno.nome_completo },
    });
    if (erroCriacao || !novoUsuario.user) return null;

    await supabaseAdmin
      .from("alunos")
      .update({ auth_user_id: novoUsuario.user.id })
      .eq("id", aluno.id);
  }

  const { data: link, error: erroLink } = await supabaseAdmin.auth.admin.generateLink({
    type: "magiclink",
    email,
  });
  if (erroLink || !link?.properties?.hashed_token) return null;
  return link.properties.hashed_token;
}

Deno.serve(
  criarHandler({
    hmac,
    async consumirTentativa(chave, maximo, bloqueioSegundos) {
      const { data, error } = await supabaseAdmin.rpc("consumir_tentativa_login_aluno", {
        p_chave: chave,
        p_maximo: maximo,
        p_bloqueio_segundos: bloqueioSegundos,
      });
      // Sem como contar, não confere: falha fechada.
      if (error || !data?.[0]) throw error ?? new Error("contador indisponível");
      return { permitido: data[0].permitido, segundosRestantes: data[0].segundos_restantes };
    },
    async devolverTentativas(chave, quantidade) {
      await supabaseAdmin.rpc("devolver_tentativas_login_aluno", {
        p_chave: chave,
        p_quantidade: quantidade,
      });
    },
    async limparTentativas(chave) {
      await supabaseAdmin.from("tentativas_login_aluno").delete().eq("chave", chave);
    },
    async buscarAlunosPorNascimento(nascimento) {
      const { data, error } = await supabaseAdmin
        .from("alunos")
        .select("id, nome_completo, nome_mae, endereco, auth_user_id")
        .eq("nascimento", nascimento);
      return error ? null : data;
    },
    gerarTokenAcesso,
  }),
);
