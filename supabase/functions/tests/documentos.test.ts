// @vitest-environment node
//
// Contrato das Edge Functions de documentos e do push de avisos (auditoria
// 2026-12-08, Etapa 3): status HTTP de recusa, mensagens fixas (sem repassar
// o texto do banco) e só caminhos da pasta do aluno chegam à remoção com
// service role. Banco e Storage entram como dependências falsas.
import { beforeAll, describe, expect, it, vi } from "vitest";
import { criarHandler as criarExcluir } from "../admin-excluir-documento/logica.ts";
import { criarHandler as criarCancelar } from "../portal-cancelar-documento/logica.ts";
import { lerAvisoId } from "../enviar-push-aviso/logica.ts";

beforeAll(() => {
  vi.stubGlobal("Deno", { env: { get: () => undefined } });
});

const ORIGEM = "https://sistema-hidro-monsenhor-demo.vercel.app";
const ALUNO = "10000000-0000-4000-8000-000000000001";
const OUTRO = "10000000-0000-4000-8000-000000000002";
const DOC = "20000000-0000-4000-8000-000000000001";
const ERRO_INTERNO_DO_BANCO = 'relation "documentos_aluno" detalhe interno';

type Rpc = { data: unknown; error: { code?: string; message?: string } | null };

function falso(rpc: Rpc) {
  const removidos: string[][] = [];
  return {
    removidos,
    deps: {
      chamarRpc: vi.fn(async () => rpc),
      removerArquivos: vi.fn(async (caminhos: string[]) => {
        removidos.push(caminhos);
        return { error: null };
      }),
    },
  };
}

function requisicao(body: unknown, comToken = true) {
  return new Request("https://exemplo.test/fn", {
    method: "POST",
    headers: {
      Origin: ORIGEM,
      "Content-Type": "application/json",
      ...(comToken ? { Authorization: "Bearer token-ficticio" } : {}),
    },
    body: JSON.stringify(body),
  });
}

const URLS_MISTURADAS = [
  `${ALUNO}/atestado-1.pdf`,
  `${OUTRO}/atestado-2.pdf`,
  `${ALUNO}/../${OUTRO}/atestado-2.pdf`,
  "https://exemplo.test/x.pdf",
];

describe("admin-excluir-documento", () => {
  const corpo = { p_documento_id: DOC };

  it("só remove do Storage caminhos da pasta do aluno do documento", async () => {
    const { deps, removidos } = falso({
      data: [{ aluno_id: ALUNO, url: URLS_MISTURADAS }],
      error: null,
    });
    const r = await criarExcluir(deps)(requisicao(corpo));
    expect(r.status).toBe(200);
    expect(await r.json()).toEqual({ ok: true });
    expect(removidos).toEqual([[`${ALUNO}/atestado-1.pdf`]]);
  });

  it("não remove nada se a resposta do banco não trouxer o aluno", async () => {
    const { deps, removidos } = falso({ data: [{ url: [`${ALUNO}/a.pdf`] }], error: null });
    const r = await criarExcluir(deps)(requisicao(corpo));
    expect(await r.json()).toEqual({ ok: true });
    expect(removidos).toEqual([]);
  });

  it("acesso negado vira mensagem fixa, sem o texto do banco", async () => {
    const { deps } = falso({
      data: null,
      error: { code: "42501", message: ERRO_INTERNO_DO_BANCO },
    });
    const r = await criarExcluir(deps)(requisicao(corpo));
    const texto = await r.text();
    expect(JSON.parse(texto)).toEqual({ ok: false, erro: "Acesso negado." });
    expect(texto).not.toContain("detalhe interno");
  });

  it("outros erros do banco viram mensagem fixa", async () => {
    const { deps } = falso({
      data: null,
      error: { code: "XX000", message: ERRO_INTERNO_DO_BANCO },
    });
    const texto = await (await criarExcluir(deps)(requisicao(corpo))).text();
    expect(JSON.parse(texto)).toEqual({ ok: false, erro: "Não foi possível excluir o documento." });
    expect(texto).not.toContain("detalhe interno");
  });

  it("documento inexistente tem mensagem própria", async () => {
    const { deps } = falso({
      data: null,
      error: { code: "P0001", message: ERRO_INTERNO_DO_BANCO },
    });
    const r = await criarExcluir(deps)(requisicao(corpo));
    expect(await r.json()).toEqual({ ok: false, erro: "Documento não encontrado." });
  });

  it("sem token responde 401 e id inválido não chega ao banco", async () => {
    const { deps } = falso({ data: [], error: null });
    expect((await criarExcluir(deps)(requisicao(corpo, false))).status).toBe(401);
    const r = await criarExcluir(deps)(requisicao({ p_documento_id: "x" }));
    expect(await r.json()).toEqual({ ok: false, erro: "Dados incompletos" });
    expect(deps.chamarRpc).not.toHaveBeenCalled();
  });
});

describe("portal-cancelar-documento", () => {
  const corpo = { p_aluno_id: ALUNO, p_documento_id: DOC };

  it("acesso negado responde 403 com mensagem fixa", async () => {
    const { deps, removidos } = falso({
      data: null,
      error: { code: "42501", message: ERRO_INTERNO_DO_BANCO },
    });
    const r = await criarCancelar(deps)(requisicao(corpo));
    expect(r.status).toBe(403);
    const texto = await r.text();
    expect(JSON.parse(texto)).toEqual({ ok: false, erro: "Acesso negado." });
    expect(texto).not.toContain("detalhe interno");
    expect(removidos).toEqual([]);
  });

  it("documento que não pode ser cancelado tem mensagem fixa", async () => {
    const { deps } = falso({
      data: null,
      error: { code: "P0001", message: ERRO_INTERNO_DO_BANCO },
    });
    const r = await criarCancelar(deps)(requisicao(corpo));
    expect(r.status).toBe(200);
    expect(await r.json()).toEqual({
      ok: false,
      erro: "Documento não encontrado ou não pode ser cancelado.",
    });
  });

  it("outros erros do banco viram mensagem fixa", async () => {
    const { deps } = falso({
      data: null,
      error: { code: "XX000", message: ERRO_INTERNO_DO_BANCO },
    });
    const texto = await (await criarCancelar(deps)(requisicao(corpo))).text();
    expect(JSON.parse(texto)).toEqual({ ok: false, erro: "Não foi possível cancelar o envio." });
  });

  it("só remove caminhos da pasta do próprio aluno", async () => {
    const { deps, removidos } = falso({ data: [{ url: URLS_MISTURADAS }], error: null });
    const r = await criarCancelar(deps)(requisicao(corpo));
    expect(await r.json()).toEqual({ ok: true });
    expect(removidos).toEqual([[`${ALUNO}/atestado-1.pdf`]]);
  });
});

describe("enviar-push-aviso: aviso_id", () => {
  it("aceita só UUID", () => {
    expect(lerAvisoId({ aviso_id: DOC })).toBe(DOC);
    for (const invalido of [undefined, null, "", "1", "abc", `${DOC},x`, 42, { aviso_id: DOC }]) {
      expect(lerAvisoId({ aviso_id: invalido })).toBeNull();
    }
    expect(lerAvisoId(null)).toBeNull();
  });
});
