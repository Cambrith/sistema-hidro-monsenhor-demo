// Lógica do login do aluno, separada de index.ts para poder ser testada sem
// rede (supabase/functions/tests). index.ts liga as dependências reais
// (service role, Auth); aqui só entram funções.
import { respostaJson, respostaPreflight } from "../_shared/cors.ts";

// Nascimento: identificar + 5 chutes do terceiro fator (como antes, quando
// só os erros contavam e o limite era 5). Toda chamada consome uma tentativa
// ANTES de conferir os dados, então rajadas simultâneas não furam o limite.
export const MAX_TENTATIVAS_NASCIMENTO = 6;
export const BLOQUEIO_NASCIMENTO_SEGUNDOS = 5 * 60;
// Limite por IP: cobre quem varia o nascimento para varrer a base. O login
// certo devolve as tentativas que gastou (escola com vários alunos num IP só).
export const MAX_TENTATIVAS_IP = 20;
export const BLOQUEIO_IP_SEGUNDOS = 15 * 60;

export type AlunoLogin = {
  id: string;
  nome_completo: string;
  nome_mae: string | null;
  endereco: string | null;
  auth_user_id: string | null;
};

export type ResultadoTentativa = { permitido: boolean; segundosRestantes: number };

export type DependenciasLogin = {
  // HMAC com segredo do servidor: a tabela de tentativas não guarda
  // nascimento nem IP em claro.
  hmac(texto: string): Promise<string>;
  // Atômico no banco (consumir_tentativa_login_aluno).
  consumirTentativa(
    chave: string,
    maximo: number,
    bloqueioSegundos: number,
  ): Promise<ResultadoTentativa>;
  devolverTentativas(chave: string, quantidade: number): Promise<void>;
  limparTentativas(chave: string): Promise<void>;
  buscarAlunosPorNascimento(nascimento: string): Promise<AlunoLogin[] | null>;
  // Cria o usuário do aluno se preciso e devolve o hashed_token do magic link.
  gerarTokenAcesso(aluno: AlunoLogin): Promise<string | null>;
};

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

// IP do cliente como o gateway do Supabase repassa. cf-connecting-ip vem da
// Cloudflare (não é forjável pelo cliente); x-forwarded-for é o fallback.
function ipDoCliente(req: Request): string | null {
  const cf = req.headers.get("cf-connecting-ip")?.trim();
  if (cf) return cf;
  const xff = req.headers.get("x-forwarded-for")?.split(",")[0]?.trim();
  return xff || null;
}

async function buscarAlunoUnico(
  deps: DependenciasLogin,
  nomeCompleto: string,
  nascimento: string,
): Promise<AlunoLogin | null> {
  const alunos = await deps.buscarAlunosPorNascimento(nascimento);
  if (!alunos) return null;
  const candidatos = alunos.filter((a) => nomesBatem(nomeCompleto, a.nome_completo));
  return candidatos.length === 1 ? candidatos[0] : null;
}

export function criarHandler(deps: DependenciasLogin) {
  return async (req: Request): Promise<Response> => {
    if (req.method === "OPTIONS") return respostaPreflight(req);
    const resposta = (body: unknown, status = 200) => respostaJson(req, body, status);

    try {
      const body = await req.json();
      const acao = body?.acao;
      const nomeCompleto: string = String(body?.nome_completo ?? "").trim();
      const nascimento: string = String(body?.nascimento ?? "");

      if (!nomeCompleto || !nascimento) {
        return resposta({ ok: false, erro: "Dados incompletos" });
      }
      if (!/^\d{4}-\d{2}-\d{2}$/.test(nascimento) || nomeCompleto.length > 200) {
        return resposta({ ok: false, erro: "Dados incompletos" });
      }
      if (acao !== "identificar" && acao !== "verificar") {
        return resposta({ ok: false, erro: "Ação desconhecida" });
      }

      // A chave de nascimento nunca depende de ter achado alguém: todas as
      // tentativas contra a mesma pessoa caem no mesmo balde, e o bloqueio
      // não revela se aquele nascimento é de um aluno real.
      const ip = ipDoCliente(req);
      const chaveIp = ip ? await deps.hmac(`ip:${ip}`) : null;
      const chave = await deps.hmac(`nascimento:${nascimento}`);

      const bloqueado = (t: ResultadoTentativa) =>
        resposta({
          ok: false,
          bloqueado: true,
          segundosRestantes: t.segundosRestantes,
          erro: "Muitas tentativas. Tente novamente mais tarde.",
        });

      if (chaveIp) {
        const tentativaIp = await deps.consumirTentativa(
          chaveIp,
          MAX_TENTATIVAS_IP,
          BLOQUEIO_IP_SEGUNDOS,
        );
        if (!tentativaIp.permitido) return bloqueado(tentativaIp);
      }
      const tentativa = await deps.consumirTentativa(
        chave,
        MAX_TENTATIVAS_NASCIMENTO,
        BLOQUEIO_NASCIMENTO_SEGUNDOS,
      );
      if (!tentativa.permitido) return bloqueado(tentativa);

      if (acao === "identificar") {
        // Resposta fixa: não consulta o cadastro, então não diz se o aluno
        // existe nem qual dado ele tem. O terceiro fator é sempre "nome da mãe
        // ou endereço". `fator: "mae"` mantém compatível quem ainda está com a
        // versão antiga do portal aberta (ela pede o nome da mãe, que vale).
        return resposta({ ok: true, fator: "mae" });
      }

      const valorTerceiroFator = String(body?.valor_terceiro_fator ?? "")
        .trim()
        .slice(0, 300);
      const aluno = await buscarAlunoUnico(deps, nomeCompleto, nascimento);

      // Aluno sem nome da mãe nem endereço cai aqui também: mesma resposta e
      // tentativa já contada. A tela orienta procurar a secretaria.
      const bate =
        !!aluno &&
        (terceiroFatorBate(valorTerceiroFator, aluno.nome_mae) ||
          terceiroFatorBate(valorTerceiroFator, aluno.endereco));

      if (!aluno || !bate) {
        return resposta({ ok: false, erro: "Dados não conferem." });
      }

      await deps.limparTentativas(chave);
      // Devolve as 2 tentativas deste login (identificar + verificar) ao IP.
      if (chaveIp) await deps.devolverTentativas(chaveIp, 2);

      const tokenHash = await deps.gerarTokenAcesso(aluno);
      if (!tokenHash) {
        return resposta({ ok: false, erro: "Falha ao gerar acesso" });
      }

      return resposta({ ok: true, token_hash: tokenHash });
    } catch {
      return resposta({ ok: false, erro: "Erro interno" }, 500);
    }
  };
}
