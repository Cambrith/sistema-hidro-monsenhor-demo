// Onde a sessão da equipe fica guardada. No modo "computador compartilhado"
// tudo (token do Supabase e sessão local) vai para o sessionStorage e some ao
// fechar o navegador; no modo normal, localStorage. A escolha em si fica no
// localStorage para a caixa já vir marcada para a próxima pessoa.

const CHAVE_MODO = "hidro-monsenhor-pc-compartilhado";

function temJanela() {
  return typeof window !== "undefined";
}

export function pcCompartilhado(): boolean {
  if (!temJanela()) return false;
  return localStorage.getItem(CHAVE_MODO) === "1";
}

function alvo(): Storage | null {
  if (!temJanela()) return null;
  return pcCompartilhado() ? sessionStorage : localStorage;
}

// Chaves de sessão: as do Supabase (sb-*) e as nossas (hidro-monsenhor-*),
// exceto a própria preferência de modo.
function ehChaveDeSessao(chave: string) {
  return (
    (chave.startsWith("sb-") && !chave.startsWith("sb-aluno-")) ||
    (chave.startsWith("hidro-monsenhor-") && chave !== CHAVE_MODO)
  );
}

function limparChavesDeSessao(armazenamento: Storage) {
  Object.keys(armazenamento)
    .filter(ehChaveDeSessao)
    .forEach((chave) => armazenamento.removeItem(chave));
}

// Chamado antes do login: grava o modo e apaga qualquer sessão que tenha
// ficado no outro armazenamento, para não reaparecer depois.
export function definirPcCompartilhado(ativo: boolean) {
  if (!temJanela()) return;
  if (ativo) {
    localStorage.setItem(CHAVE_MODO, "1");
    limparChavesDeSessao(localStorage);
  } else {
    localStorage.removeItem(CHAVE_MODO);
    limparChavesDeSessao(sessionStorage);
  }
}

// Adaptador no formato que o supabase-js espera em `auth.storage`.
export const armazenamentoSessao = {
  getItem(chave: string): string | null {
    return alvo()?.getItem(chave) ?? null;
  },
  setItem(chave: string, valor: string) {
    alvo()?.setItem(chave, valor);
  },
  removeItem(chave: string) {
    if (!temJanela()) return;
    localStorage.removeItem(chave);
    sessionStorage.removeItem(chave);
  },
};
