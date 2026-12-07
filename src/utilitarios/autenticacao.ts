import { supabase } from "@/utilitarios/supabase";
import { armazenamentoSessao, definirPcCompartilhado } from "@/utilitarios/armazenamento-sessao";

const KEY = "hidro-monsenhor-session";
const KEY_ATIVIDADE = "hidro-monsenhor-ultima-atividade";
const HORA_MS = 60 * 60 * 1000;

// Duração máxima de uma sessão, contada a partir do login (não renova).
const DURACAO_SESSAO_MS: Record<Perfil, number> = {
  Administrador: 8 * HORA_MS,
  Recepção: 12 * HORA_MS,
  Professor: 12 * HORA_MS,
};

// Sem interação por este tempo, a sessão é encerrada.
export const LIMITE_INATIVIDADE_MS: Record<Perfil, number> = {
  Administrador: 30 * 60 * 1000,
  Recepção: 30 * 60 * 1000,
  Professor: 60 * 60 * 1000,
};

export type Perfil = "Administrador" | "Recepção" | "Professor";

export type Sessao = {
  usuario: string;
  nome: string;
  email: string;
  perfil: Perfil;
  expiresAt: number;
};

export type Permissao =
  | "painel"
  | "pre-cadastros"
  | "alunos"
  | "turmas"
  | "presenca"
  | "avisos"
  | "relatorios"
  | "seguranca";

export const permissoesPorPerfil: Record<Perfil, Permissao[]> = {
  Administrador: [
    "painel",
    "pre-cadastros",
    "alunos",
    "turmas",
    "presenca",
    "avisos",
    "relatorios",
    "seguranca",
  ],

  Recepção: ["painel", "pre-cadastros", "alunos", "turmas", "presenca", "avisos", "relatorios"],

  Professor: ["painel", "turmas", "presenca"],
};

function normalizarLogin(valor: string) {
  return valor
    .trim()
    .toLowerCase()
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "");
}

function loginParaEmail(usuario: string) {
  const login = normalizarLogin(usuario);

  if (usuario.includes("@")) {
    return usuario.trim().toLowerCase();
  }

  if (login === "administracao" || login === "admin" || login === "administrador") {
    return "administracao@demo.example.com";
  }

  if (login === "recepcao" || login === "recep" || login === "atendimento") {
    return "recepcao@demo.example.com";
  }

  if (login === "professor" || login === "prof" || login === "docente") {
    return "professor@demo.example.com";
  }

  return "";
}

function usuarioPorEmail(email: string) {
  if (email === "administracao@demo.example.com") return "administracao";
  if (email === "recepcao@demo.example.com") return "recepcao";
  if (email === "professor@demo.example.com") return "professor";

  return email;
}

function perfilValido(valor: unknown): valor is Perfil {
  return valor === "Administrador" || valor === "Recepção" || valor === "Professor";
}

function limparSessaoLocal() {
  armazenamentoSessao.removeItem(KEY);
  armazenamentoSessao.removeItem(KEY_ATIVIDADE);
}

export function registrarAtividade() {
  if (typeof window === "undefined") return;
  armazenamentoSessao.setItem(KEY_ATIVIDADE, String(Date.now()));
}

// Lê a sessão local e diz se ela existia mas venceu (por tempo total ou por
// inatividade) -- nesse caso o token do Supabase também tem que sair.
function lerSessao(): { sessao: Sessao | null; expirada: boolean } {
  try {
    const raw = armazenamentoSessao.getItem(KEY);
    if (!raw) return { sessao: null, expirada: false };

    const sessao = JSON.parse(raw) as Sessao;
    if (!sessao?.usuario || !sessao?.perfil || !sessao?.email || !perfilValido(sessao.perfil)) {
      limparSessaoLocal();
      return { sessao: null, expirada: false };
    }

    const agora = Date.now();
    const ultimaAtividade = Number(armazenamentoSessao.getItem(KEY_ATIVIDADE) ?? 0);
    const venceu = !sessao.expiresAt || agora > sessao.expiresAt;
    const inativa =
      ultimaAtividade > 0 && agora - ultimaAtividade > LIMITE_INATIVIDADE_MS[sessao.perfil];

    // Não apaga aqui: a sessão vencida fica registrada até
    // sincronizarSessao/encerrarSessaoNesteNavegador derrubar também o token
    // do Supabase. Se fosse apagada numa simples leitura, a próxima
    // sincronização a reconstruiria a partir do token ainda válido.
    if (venceu || inativa) return { sessao: null, expirada: true };
    return { sessao, expirada: false };
  } catch {
    limparSessaoLocal();
    return { sessao: null, expirada: false };
  }
}

export function getSessao(): Sessao | null {
  if (typeof window === "undefined") return null;
  return lerSessao().sessao;
}

/**
 * Valida a sessão antes de qualquer decisão de acesso (chamada no
 * `beforeLoad` das rotas do painel):
 * - sem sessão do Supabase, não há sessão;
 * - sessão local vencida (8-12 h) ou parada por inatividade derruba também o
 *   token do Supabase, forçando novo login;
 * - perfil e nome vêm SEMPRE da tabela `perfis`, nunca do armazenamento
 *   local (que o usuário pode editar).
 *
 * `getSessao()` continua síncrona para leituras de interface; a autorização
 * real dos dados é feita pela RLS/RPCs no banco.
 */
export async function sincronizarSessao(): Promise<Sessao | null> {
  if (typeof window === "undefined") return null;

  const { data } = await supabase.auth.getSession();

  if (!data.session) {
    limparSessaoLocal();
    return null;
  }

  const { sessao: sessaoLocal, expirada } = lerSessao();
  // Quem tem verificação em duas etapas e parou na etapa do código (token
  // ainda aal1) não entra só com a senha.
  if (expirada || (await precisaCodigoMfa())) {
    await encerrarSessaoNesteNavegador();
    return null;
  }

  const { data: perfilData, error } = await supabase
    .from("perfis")
    .select("nome, perfil, ativo")
    .eq("user_id", data.session.user.id)
    .eq("ativo", true)
    .maybeSingle();

  if (error || !perfilData || !perfilValido(perfilData.perfil)) {
    await encerrarSessaoNesteNavegador();
    return null;
  }

  const email = data.session.user.email ?? "";
  const limite = Date.now() + DURACAO_SESSAO_MS[perfilData.perfil];
  const mesmaPessoa = sessaoLocal?.email === email;
  const sessao: Sessao = {
    usuario: usuarioPorEmail(email),
    nome: perfilData.nome,
    email,
    perfil: perfilData.perfil,
    // Mantém o prazo original (nunca estende); sessões antigas, de antes do
    // limite de 8-12 h, são encurtadas para o novo teto.
    expiresAt: mesmaPessoa ? Math.min(sessaoLocal.expiresAt, limite) : limite,
  };

  armazenamentoSessao.setItem(KEY, JSON.stringify(sessao));
  if (!armazenamentoSessao.getItem(KEY_ATIVIDADE)) registrarAtividade();

  return sessao;
}

// Verificação em duas etapas (TOTP) [A-03]: só é pedida para quem já
// pareou um app autenticador; contas sem fator continuam entrando só com a
// senha. A exigência no banco (aal2 para Administrador) é um passo manual:
// supabase/manual/exigir_aal2_administrador.sql.
async function precisaCodigoMfa(): Promise<boolean> {
  const { data, error } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
  if (error || !data) return false;
  return data.nextLevel === "aal2" && data.currentLevel !== "aal2";
}

async function montarSessao(userId: string, email: string): Promise<Sessao | null> {
  const { data: perfilData, error: perfilError } = await supabase
    .from("perfis")
    .select("nome, perfil, ativo")
    .eq("user_id", userId)
    .eq("ativo", true)
    .maybeSingle();

  if (perfilError || !perfilData || !perfilValido(perfilData.perfil)) {
    console.error(perfilError);
    await encerrarSessaoNesteNavegador();
    return null;
  }

  const sessao: Sessao = {
    usuario: usuarioPorEmail(email),
    nome: perfilData.nome,
    email,
    perfil: perfilData.perfil,
    expiresAt: Date.now() + DURACAO_SESSAO_MS[perfilData.perfil],
  };

  armazenamentoSessao.setItem(KEY, JSON.stringify(sessao));
  registrarAtividade();

  return sessao;
}

/**
 * Primeiro passo do login. Devolve a sessão, `null` (dados inválidos) ou
 * "mfa" quando a conta tem app autenticador e falta o código de 6 dígitos
 * (concluir com `concluirLoginMfa`).
 */
export async function entrar(
  usuario: string,
  senha: string,
  computadorCompartilhado = false,
): Promise<Sessao | null | "mfa"> {
  if (typeof window === "undefined") return null;

  const email = loginParaEmail(usuario);
  const password = senha.trim();

  if (!email || !password) return null;

  // Precisa vir antes do login: decide onde o supabase-js grava o token.
  definirPcCompartilhado(computadorCompartilhado);

  const { data: authData, error: authError } = await supabase.auth.signInWithPassword({
    email,
    password,
  });

  if (authError || !authData.user) {
    console.error(authError);
    return null;
  }

  if (await precisaCodigoMfa()) return "mfa";

  return montarSessao(authData.user.id, authData.user.email ?? email);
}

export async function concluirLoginMfa(codigo: string): Promise<Sessao | null> {
  if (typeof window === "undefined") return null;

  const { data: fatores, error: erroFatores } = await supabase.auth.mfa.listFactors();
  const totp = fatores?.totp.find((fator) => fator.status === "verified");
  if (erroFatores || !totp) return null;

  const { error } = await supabase.auth.mfa.challengeAndVerify({
    factorId: totp.id,
    code: codigo.replace(/\s/g, ""),
  });
  if (error) return null;

  const { data } = await supabase.auth.getUser();
  if (!data.user) return null;
  return montarSessao(data.user.id, data.user.email ?? "");
}

export async function sair() {
  if (typeof window === "undefined") return;

  limparSessaoLocal();
  await supabase.auth.signOut();
}

// Encerramento automático (prazo ou inatividade): só neste navegador. O
// signOut padrão é global e, com contas compartilhadas, derrubaria a sessão
// dos colegas logados na mesma conta em outros computadores.
export async function encerrarSessaoNesteNavegador() {
  if (typeof window === "undefined") return;

  limparSessaoLocal();
  await supabase.auth.signOut({ scope: "local" });
}

export function getPermissoes(): Permissao[] {
  const sessao = getSessao();

  if (!sessao) return [];

  return permissoesPorPerfil[sessao.perfil] ?? [];
}

export function podeAcessar(permissao: Permissao): boolean {
  const sessao = getSessao();

  if (!sessao) return false;

  return permissoesPorPerfil[sessao.perfil]?.includes(permissao) ?? false;
}

export function temSessao(): boolean {
  return getSessao() !== null;
}
