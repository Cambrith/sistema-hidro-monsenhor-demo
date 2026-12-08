// @vitest-environment node
//
// Contrato da Edge Function garantir-usuario-aluno (auditoria fase 1, itens
// 5a–5d). A lógica roda sem rede: o banco e o Auth entram como dependências
// falsas, com dados fictícios.
import { beforeAll, describe, expect, it, vi } from "vitest";
import {
  criarHandler,
  type AlunoLogin,
  type DependenciasLogin,
} from "../garantir-usuario-aluno/logica.ts";

beforeAll(() => {
  vi.stubGlobal("Deno", { env: { get: () => undefined } });
});

const ORIGEM = "https://sistema-hidro-monsenhor-demo.vercel.app";
const IP = "203.0.113.7";

type Cadastro = { nascimento: string; aluno: AlunoLogin };

const COMPLETO: Cadastro = {
  nascimento: "2015-03-15",
  aluno: {
    id: "10000000-0000-4000-8000-000000000001",
    nome_completo: "Ana Clara Exemplo",
    nome_mae: "Maria Exemplo Silva",
    endereco: "Rua Ficticia 10",
    auth_user_id: null,
  },
};
const SO_ENDERECO: Cadastro = {
  nascimento: "2014-01-02",
  aluno: {
    id: "10000000-0000-4000-8000-000000000002",
    nome_completo: "Bruno Teste Ficticio",
    nome_mae: null,
    endereco: "Avenida Exemplo 20",
    auth_user_id: null,
  },
};
const MANUAL: Cadastro = {
  nascimento: "2013-05-06",
  aluno: {
    id: "10000000-0000-4000-8000-000000000003",
    nome_completo: "Carla Sem Dados",
    nome_mae: null,
    endereco: null,
    auth_user_id: null,
  },
};

// Contador em memória com a mesma regra do banco: libera até `maximo`,
// bloqueia a seguinte. Cada chamada é atômica (JS tem uma thread só).
function criarDependencias(cadastros: Cadastro[] = [COMPLETO, SO_ENDERECO, MANUAL]) {
  const contadores = new Map<string, number>();
  const registro = {
    consumidas: [] as string[],
    limpas: [] as string[],
    devolvidas: [] as Array<[string, number]>,
    buscas: 0,
    tokens: 0,
  };
  const deps: DependenciasLogin = {
    hmac: async (texto) => `hmac:${texto}`,
    consumirTentativa: async (chave, maximo) => {
      const total = (contadores.get(chave) ?? 0) + 1;
      contadores.set(chave, total);
      registro.consumidas.push(chave);
      return total > maximo
        ? { permitido: false, segundosRestantes: 300 }
        : { permitido: true, segundosRestantes: 0 };
    },
    devolverTentativas: async (chave, quantidade) => {
      registro.devolvidas.push([chave, quantidade]);
      contadores.set(chave, Math.max(0, (contadores.get(chave) ?? 0) - quantidade));
    },
    limparTentativas: async (chave) => {
      registro.limpas.push(chave);
      contadores.delete(chave);
    },
    buscarAlunosPorNascimento: async (nascimento) => {
      registro.buscas++;
      return cadastros.filter((c) => c.nascimento === nascimento).map((c) => c.aluno);
    },
    gerarTokenAcesso: async () => {
      registro.tokens++;
      return "token-ficticio";
    },
  };
  return { deps, registro };
}

function pedido(corpo: Record<string, unknown>, ip = IP) {
  return new Request("https://exemplo.supabase.co/functions/v1/garantir-usuario-aluno", {
    method: "POST",
    headers: { "Content-Type": "application/json", Origin: ORIGEM, "cf-connecting-ip": ip },
    body: JSON.stringify(corpo),
  });
}

async function chamar(
  handler: (req: Request) => Promise<Response>,
  corpo: Record<string, unknown>,
  ip?: string,
) {
  const res = await handler(pedido(corpo, ip));
  return { status: res.status, texto: await res.text() };
}

const identificar = (c: { nome: string; nascimento: string }) => ({
  acao: "identificar",
  nome_completo: c.nome,
  nascimento: c.nascimento,
});
const verificar = (c: { nome: string; nascimento: string }, fator: string) => ({
  acao: "verificar",
  nome_completo: c.nome,
  nascimento: c.nascimento,
  valor_terceiro_fator: fator,
});

describe("identificar não revela se o aluno existe", () => {
  it("[5a] resposta idêntica para aluno completo, só com endereço, sem dados e inexistente", async () => {
    const respostas = [];
    for (const c of [
      { nome: COMPLETO.aluno.nome_completo, nascimento: COMPLETO.nascimento },
      { nome: SO_ENDERECO.aluno.nome_completo, nascimento: SO_ENDERECO.nascimento },
      { nome: MANUAL.aluno.nome_completo, nascimento: MANUAL.nascimento },
      { nome: "Pessoa Que Nao Existe", nascimento: "2001-01-01" },
    ]) {
      const { deps } = criarDependencias();
      respostas.push(await chamar(criarHandler(deps), identificar(c)));
    }
    expect(new Set(respostas.map((r) => `${r.status} ${r.texto}`)).size).toBe(1);
    expect(respostas[0].status).toBe(200);
    expect(respostas[0].texto).not.toMatch(/endereco|manual/);
  });

  it("[5c] toda chamada conta, por nascimento e por IP, exista o aluno ou não", async () => {
    for (const c of [
      { nome: COMPLETO.aluno.nome_completo, nascimento: COMPLETO.nascimento },
      { nome: "Pessoa Que Nao Existe", nascimento: "2001-01-01" },
    ]) {
      const { deps, registro } = criarDependencias();
      await chamar(criarHandler(deps), identificar(c));
      expect(registro.consumidas).toEqual([`hmac:ip:${IP}`, `hmac:nascimento:${c.nascimento}`]);
    }
  });
});

describe("verificar", () => {
  it("[5b] aluno sem nome da mãe nem endereço conta falha e recebe a mesma resposta de dado errado", async () => {
    const manual = criarDependencias();
    const r1 = await chamar(
      criarHandler(manual.deps),
      verificar(
        { nome: MANUAL.aluno.nome_completo, nascimento: MANUAL.nascimento },
        "Qualquer Nome",
      ),
    );
    expect(manual.registro.consumidas).toContain(`hmac:nascimento:${MANUAL.nascimento}`);
    expect(manual.registro.limpas).toEqual([]);
    expect(manual.registro.tokens).toBe(0);

    const errado = criarDependencias();
    const r2 = await chamar(
      criarHandler(errado.deps),
      verificar(
        { nome: COMPLETO.aluno.nome_completo, nascimento: COMPLETO.nascimento },
        "Outra Pessoa",
      ),
    );
    const inexistente = criarDependencias();
    const r3 = await chamar(
      criarHandler(inexistente.deps),
      verificar({ nome: "Pessoa Que Nao Existe", nascimento: "2001-01-01" }, "Outra Pessoa"),
    );

    expect(r1).toEqual(r2);
    expect(r2).toEqual(r3);
    expect(r1.texto).not.toMatch(/recep/i);
  });

  it("aceita nome da mãe ou endereço e, no acerto, zera o nascimento e devolve o IP", async () => {
    for (const fator of ["Maria Exemplo Silva", "Rua Ficticia 10"]) {
      const { deps, registro } = criarDependencias();
      const r = await chamar(
        criarHandler(deps),
        verificar({ nome: COMPLETO.aluno.nome_completo, nascimento: COMPLETO.nascimento }, fator),
      );
      expect(JSON.parse(r.texto)).toEqual({ ok: true, token_hash: "token-ficticio" });
      expect(registro.limpas).toEqual([`hmac:nascimento:${COMPLETO.nascimento}`]);
      expect(registro.devolvidas).toEqual([[`hmac:ip:${IP}`, 2]]);
    }
  });

  it("[5d] rajada simultânea: só o limite chega a conferir o dado; o resto volta bloqueado", async () => {
    const { deps, registro } = criarDependencias();
    const handler = criarHandler(deps);
    const respostas = await Promise.all(
      Array.from({ length: 20 }, () =>
        chamar(
          handler,
          verificar(
            { nome: COMPLETO.aluno.nome_completo, nascimento: COMPLETO.nascimento },
            "Chute Errado",
          ),
        ),
      ),
    );
    const bloqueadas = respostas.filter((r) => JSON.parse(r.texto).bloqueado === true);
    expect(registro.buscas).toBe(6);
    expect(bloqueadas).toHaveLength(14);
  });

  it("bloqueado não consulta o cadastro", async () => {
    const { deps, registro } = criarDependencias();
    deps.consumirTentativa = async () => ({ permitido: false, segundosRestantes: 120 });
    const r = await chamar(
      criarHandler(deps),
      verificar(
        { nome: COMPLETO.aluno.nome_completo, nascimento: COMPLETO.nascimento },
        "Maria Exemplo Silva",
      ),
    );
    expect(JSON.parse(r.texto)).toMatchObject({
      ok: false,
      bloqueado: true,
      segundosRestantes: 120,
    });
    expect(registro.buscas).toBe(0);
  });
});

describe("entrada inválida", () => {
  it("nascimento fora do formato e nome gigante não consomem tentativa nem consultam", async () => {
    const { deps, registro } = criarDependencias();
    const handler = criarHandler(deps);
    await chamar(handler, { acao: "verificar", nome_completo: "Ana", nascimento: "15/03/2015" });
    await chamar(handler, {
      acao: "verificar",
      nome_completo: "a".repeat(201),
      nascimento: "2015-03-15",
    });
    expect(registro.consumidas).toEqual([]);
    expect(registro.buscas).toBe(0);
  });
});
