import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { respostaJson, respostaPreflight } from "../_shared/cors.ts";

const supabaseAdmin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

const MAX_TENTATIVAS = 5;
const BLOQUEIO_MS = 5 * 60 * 1000;
// Limite por IP: cobre quem varia o nascimento para varrer a base.
const MAX_FALHAS_IP = 20;
const BLOQUEIO_IP_MS = 15 * 60 * 1000;

function normalizar(s: string): string {
  return s
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .replace(/['´`]/g, "")
    .replace(/[^a-z0-9\s]/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function palavras(s: string): string[] {
  return normalizar(s).split(" ").filter(Boolean);
}

function todasPalavrasBatem(menor: string[], maior: string[]): boolean {
  const maiorSet = new Set(maior);
  return menor.every((p) => {
    if (maiorSet.has(p)) return true;
    return maior.some(
      (m) => (p.length === 1 && m.startsWith(p)) || (m.length === 1 && p.startsWith(m)),
    );
  });
}

function nomesBatem(digitado: string, registrado: string | null): boolean {
  if (!registrado) return false;
  const pDigitado = palavras(digitado);
  const pRegistrado = palavras(registrado);
  if (pDigitado.length === 0 || pRegistrado.length === 0) return false;
  const [menor, maior] =
    pDigitado.length <= pRegistrado.length ? [pDigitado, pRegistrado] : [pRegistrado, pDigitado];
  return todasPalavrasBatem(menor, maior);
}

// Partículas de ligação de nome próprio em português -- carregam zero
// informação de identidade (aparecem em quase todo nome), mas contavam
// como "palavra válida" no terceiro fator, tornando chutes como "da Silva"
// capazes de passar por uma fração grande da base sem saber o nome real.
const PARTICULAS = new Set(["da", "de", "do", "das", "dos", "e"]);

// Versão mais rígida, só pro terceiro fator (nome da mãe / endereço).
// Diferente de nomesBatem: não aceita mais inicial solta como coringa,
// exclui partículas de ligação, e exige pelo menos 2 palavras completas
// e significativas batendo (ou 1, se o dado cadastrado só tiver 1 mesmo).
function terceiroFatorBate(digitado: string, registrado: string | null): boolean {
  if (!registrado) return false;
  const pDigitado = palavras(digitado).filter((p) => p.length > 1 && !PARTICULAS.has(p));
  const registradoSet = new Set(
    palavras(registrado).filter((p) => p.length > 1 && !PARTICULAS.has(p)),
  );
  if (pDigitado.length === 0 || registradoSet.size === 0) return false;

  const acertos = pDigitado.filter((p) => registradoSet.has(p)).length;
  const minimoNecessario = Math.min(2, registradoSet.size);
  return acertos >= minimoNecessario;
}

// A chave de rate-limit depende só do nascimento -- nunca do resultado da
// busca por aluno. buscarAlunoUnico sempre filtra por nascimento exato
// antes de qualquer fuzzy match de nome, então é impossível alcançar um
// aluno fornecendo um nascimento diferente do dele: todas as tentativas
// contra a mesma pessoa caem no mesmo balde, não importa como o nome foi
// grafado. E como a chave nunca depende de ter encontrado alguém, o
// bloqueio em si não vaza se aquele nascimento corresponde a um aluno real.
//
// A chave é um HMAC com segredo do servidor (LOGIN_HMAC_SECRET; na falta
// dele, a service role key): um SHA-256 puro do nascimento podia ser
// revertido por força bruta (são poucas datas possíveis) por quem lesse a
// tabela de tentativas.
let chaveHmac: Promise<CryptoKey> | null = null;

function obterChaveHmac(): Promise<CryptoKey> {
  if (!chaveHmac) {
    const segredo =
      Deno.env.get("LOGIN_HMAC_SECRET") ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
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

function chaveTentativa(nascimento: string): Promise<string> {
  return hmac(`nascimento:${nascimento}`);
}

// IP do cliente como o gateway do Supabase repassa. cf-connecting-ip vem da
// Cloudflare (não é forjável pelo cliente); x-forwarded-for é o fallback.
function ipDoCliente(req: Request): string | null {
  const cf = req.headers.get("cf-connecting-ip")?.trim();
  if (cf) return cf;
  const xff = req.headers.get("x-forwarded-for")?.split(",")[0]?.trim();
  return xff || null;
}

type Aluno = {
  id: string;
  nome_completo: string;
  nome_mae: string | null;
  endereco: string | null;
  auth_user_id: string | null;
};

type LinhaTentativa = { falhas: number; bloqueado_ate: string | null } | null;

async function lerTentativa(chave: string): Promise<LinhaTentativa> {
  const { data } = await supabaseAdmin
    .from("tentativas_login_aluno")
    .select("falhas, bloqueado_ate")
    .eq("chave", chave)
    .maybeSingle();
  return data ?? null;
}

function statusBloqueio(tentativa: LinhaTentativa): { bloqueado: boolean; segundosRestantes: number } {
  if (!tentativa?.bloqueado_ate) return { bloqueado: false, segundosRestantes: 0 };
  const restanteMs = new Date(tentativa.bloqueado_ate).getTime() - Date.now();
  if (restanteMs <= 0) return { bloqueado: false, segundosRestantes: 0 };
  return { bloqueado: true, segundosRestantes: Math.ceil(restanteMs / 1000) };
}

async function registrarFalha(
  chave: string,
  tentativa: LinhaTentativa,
  maximo = MAX_TENTATIVAS,
  bloqueioMs = BLOQUEIO_MS,
) {
  const falhas = (tentativa?.falhas ?? 0) + 1;
  const bloqueadoAte =
    falhas >= maximo ? new Date(Date.now() + bloqueioMs).toISOString() : null;

  await supabaseAdmin.from("tentativas_login_aluno").upsert({
    chave,
    falhas: bloqueadoAte ? 0 : falhas,
    bloqueado_ate: bloqueadoAte,
    atualizado_em: new Date().toISOString(),
  });
}

async function limparFalhas(chave: string) {
  await supabaseAdmin.from("tentativas_login_aluno").delete().eq("chave", chave);
}

async function buscarAlunoUnico(nomeCompleto: string, nascimento: string): Promise<Aluno | null> {
  const { data, error } = await supabaseAdmin
    .from("alunos")
    .select("id, nome_completo, nome_mae, endereco, auth_user_id")
    .eq("nascimento", nascimento);

  if (error || !data) return null;

  const candidatos = data.filter((a) => nomesBatem(nomeCompleto, a.nome_completo));
  return candidatos.length === 1 ? candidatos[0] : null;
}

function fatorDe(aluno: Aluno | null): "mae" | "endereco" | "manual" {
  if (!aluno) return "mae";
  if (aluno.nome_mae) return "mae";
  if (aluno.endereco) return "endereco";
  return "manual";
}

async function obterEmailDoAluno(aluno: Aluno): Promise<{ email: string; precisaCriar: boolean }> {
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

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return respostaPreflight(req);
  const resposta = (body: unknown, status = 200) => respostaJson(req, body, status);

  try {
    const body = await req.json();
    const acao = body?.acao;
    const nomeCompleto: string = (body?.nome_completo ?? "").trim();
    const nascimento: string = body?.nascimento ?? "";

    if (!nomeCompleto || !nascimento) {
      return resposta({ ok: false, erro: "Dados incompletos" });
    }

    if (!/^\d{4}-\d{2}-\d{2}$/.test(nascimento) || nomeCompleto.length > 200) {
      return resposta({ ok: false, erro: "Dados incompletos" });
    }

    const ip = ipDoCliente(req);
    const chaveIp = ip ? await hmac(`ip:${ip}`) : null;
    const tentativaIp = chaveIp ? await lerTentativa(chaveIp) : null;

    const chave = await chaveTentativa(nascimento);
    const tentativaAtual = await lerTentativa(chave);
    const bloqueioIp = statusBloqueio(tentativaIp);
    const bloqueioNascimento = statusBloqueio(tentativaAtual);
    const bloqueio = bloqueioIp.bloqueado ? bloqueioIp : bloqueioNascimento;

    const falhou = async () => {
      await registrarFalha(chave, tentativaAtual);
      if (chaveIp) await registrarFalha(chaveIp, tentativaIp, MAX_FALHAS_IP, BLOQUEIO_IP_MS);
    };

    if (bloqueio.bloqueado) {
      return resposta({
        ok: false,
        bloqueado: true,
        segundosRestantes: bloqueio.segundosRestantes,
        erro: "Muitas tentativas. Tente novamente mais tarde.",
      });
    }

    if (acao === "identificar") {
      const aluno = await buscarAlunoUnico(nomeCompleto, nascimento);
      const fator = fatorDe(aluno);

      if (!aluno) {
        await falhou();
      }

      return resposta({ ok: true, fator });
    }

    if (acao === "verificar") {
      const valorTerceiroFator: string = String(body?.valor_terceiro_fator ?? "").trim().slice(0, 300);
      const aluno = await buscarAlunoUnico(nomeCompleto, nascimento);

      // Sem nome da mãe nem endereço cadastrados não há terceiro fator
      // possível: recusa explícita, o acesso é liberado pela recepção.
      if (aluno && fatorDe(aluno) === "manual") {
        return resposta({ ok: false, erro: "Procure a recepção para liberar seu acesso." });
      }

      const bate =
        !!aluno &&
        (terceiroFatorBate(valorTerceiroFator, aluno.nome_mae) ||
          terceiroFatorBate(valorTerceiroFator, aluno.endereco));

      if (!aluno || !bate) {
        await falhou();
        return resposta({ ok: false, erro: "Dados não conferem" });
      }

      await limparFalhas(chave);

      const { email, precisaCriar } = await obterEmailDoAluno(aluno);

      if (precisaCriar) {
        const { data: novoUsuario, error: erroCriacao } = await supabaseAdmin.auth.admin.createUser({
          email,
          password: crypto.randomUUID(),
          email_confirm: true,
          app_metadata: { aluno_id: aluno.id },
          user_metadata: { aluno_id: aluno.id, nome: aluno.nome_completo },
        });

        if (erroCriacao || !novoUsuario.user) {
          return resposta({ ok: false, erro: "Falha ao preparar acesso" });
        }

        await supabaseAdmin
          .from("alunos")
          .update({ auth_user_id: novoUsuario.user.id })
          .eq("id", aluno.id);
      }

      const { data: link, error: erroLink } = await supabaseAdmin.auth.admin.generateLink({
        type: "magiclink",
        email,
      });

      if (erroLink || !link?.properties?.hashed_token) {
        return resposta({ ok: false, erro: "Falha ao gerar acesso" });
      }

      return resposta({ ok: true, token_hash: link.properties.hashed_token });
    }

    return resposta({ ok: false, erro: "Ação desconhecida" });
  } catch {
    return resposta({ ok: false, erro: "Erro interno" }, 500);
  }
});
