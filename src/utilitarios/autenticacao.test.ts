import { beforeEach, describe, expect, it, vi } from "vitest";

// Supabase simulado: sessão do Auth e linha de `perfis` controladas pelo teste.
const estado = vi.hoisted(() => ({
  sessaoAuth: null as null | { user: { id: string; email: string } },
  perfil: null as null | { nome: string; perfil: string; ativo: boolean },
  signOut: vi.fn(async (_opcoes?: { scope?: string }) => ({ error: null })),
  aal: { currentLevel: "aal1", nextLevel: "aal1" },
}));

vi.mock("@/utilitarios/supabase", () => {
  const consulta = {
    select: () => consulta,
    eq: () => consulta,
    maybeSingle: async () => ({ data: estado.perfil, error: null }),
  };
  return {
    supabase: {
      auth: {
        getSession: async () => ({ data: { session: estado.sessaoAuth } }),
        signOut: estado.signOut,
        mfa: {
          getAuthenticatorAssuranceLevel: async () => ({ data: estado.aal, error: null }),
        },
      },
      from: () => consulta,
    },
  };
});

import { getSessao, registrarAtividade, sincronizarSessao } from "./autenticacao";
import { definirPcCompartilhado } from "./armazenamento-sessao";

const KEY = "hidro-monsenhor-session";
const KEY_ATIVIDADE = "hidro-monsenhor-ultima-atividade";
const HORA = 60 * 60 * 1000;

function gravarSessaoLocal(dados: Record<string, unknown>, armazenamento: Storage = localStorage) {
  armazenamento.setItem(
    KEY,
    JSON.stringify({
      usuario: "professor",
      nome: "Pessoa Teste",
      email: "professor@exemplo.test",
      perfil: "Professor",
      expiresAt: Date.now() + HORA,
      ...dados,
    }),
  );
}

beforeEach(() => {
  localStorage.clear();
  sessionStorage.clear();
  estado.sessaoAuth = { user: { id: "u1", email: "professor@exemplo.test" } };
  estado.perfil = { nome: "Pessoa Teste", perfil: "Professor", ativo: true };
  estado.signOut.mockClear();
  estado.aal = { currentLevel: "aal1", nextLevel: "aal1" };
});

describe("sincronizarSessao", () => {
  it("[B-01] perfil sempre vem do banco, não do armazenamento local", async () => {
    gravarSessaoLocal({ perfil: "Administrador" }); // adulterado no navegador
    registrarAtividade();
    const sessao = await sincronizarSessao();
    expect(sessao?.perfil).toBe("Professor");
    expect(getSessao()?.perfil).toBe("Professor");
  });

  it("sem linha ativa em perfis, encerra só neste navegador", async () => {
    gravarSessaoLocal({});
    estado.perfil = null;
    expect(await sincronizarSessao()).toBeNull();
    expect(estado.signOut).toHaveBeenCalledWith({ scope: "local" });
  });

  it("[M-04] sessão vencida derruba o token do Supabase (escopo local)", async () => {
    gravarSessaoLocal({ expiresAt: Date.now() - 1000 });
    expect(await sincronizarSessao()).toBeNull();
    expect(estado.signOut).toHaveBeenCalledWith({ scope: "local" });
  });

  it("[M-04] inatividade acima do limite encerra a sessão", async () => {
    gravarSessaoLocal({});
    localStorage.setItem(KEY_ATIVIDADE, String(Date.now() - 61 * 60 * 1000)); // Professor: 60 min
    expect(getSessao()).toBeNull();
    expect(await sincronizarSessao()).toBeNull();
  });

  it("[M-04] dentro do limite de inatividade a sessão continua", async () => {
    gravarSessaoLocal({});
    localStorage.setItem(KEY_ATIVIDADE, String(Date.now() - 20 * 60 * 1000));
    expect(await sincronizarSessao()).not.toBeNull();
    expect(estado.signOut).not.toHaveBeenCalled();
  });

  it("[M-04] sessões antigas de 30-60 dias são encurtadas para o novo teto", async () => {
    gravarSessaoLocal({ expiresAt: Date.now() + 50 * 24 * HORA });
    const sessao = await sincronizarSessao();
    expect(sessao!.expiresAt).toBeLessThanOrEqual(Date.now() + 12 * HORA);
  });

  it("nunca estende o prazo original", async () => {
    const prazo = Date.now() + 2 * HORA;
    gravarSessaoLocal({ expiresAt: prazo });
    expect((await sincronizarSessao())!.expiresAt).toBe(prazo);
  });

  it("[A-03] conta com app autenticador parada na etapa do código não entra", async () => {
    gravarSessaoLocal({});
    estado.aal = { currentLevel: "aal1", nextLevel: "aal2" };
    expect(await sincronizarSessao()).toBeNull();
    expect(estado.signOut).toHaveBeenCalledWith({ scope: "local" });
  });

  it("[A-03] com o código confirmado (aal2) a sessão vale", async () => {
    gravarSessaoLocal({});
    estado.aal = { currentLevel: "aal2", nextLevel: "aal2" };
    expect(await sincronizarSessao()).not.toBeNull();
  });

  it("sem sessão no Supabase, não há sessão", async () => {
    gravarSessaoLocal({});
    estado.sessaoAuth = null;
    expect(await sincronizarSessao()).toBeNull();
    expect(localStorage.getItem(KEY)).toBeNull();
  });
});

describe("computador compartilhado", () => {
  it("guarda a sessão no sessionStorage e limpa o localStorage", async () => {
    gravarSessaoLocal({}, localStorage);
    localStorage.setItem("sb-projeto-auth-token", "token-antigo");
    localStorage.setItem("sb-aluno-auth-token", "token-do-aluno");

    definirPcCompartilhado(true);
    expect(localStorage.getItem(KEY)).toBeNull();
    expect(localStorage.getItem("sb-projeto-auth-token")).toBeNull();
    expect(localStorage.getItem("sb-aluno-auth-token")).toBe("token-do-aluno");

    const sessao = await sincronizarSessao();
    expect(sessao).not.toBeNull();
    expect(sessionStorage.getItem(KEY)).not.toBeNull();
    expect(localStorage.getItem(KEY)).toBeNull();

    definirPcCompartilhado(false);
    expect(sessionStorage.getItem(KEY)).toBeNull();
  });
});
