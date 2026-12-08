// @vitest-environment node
//
// Magic bytes dos documentos (auditoria 2026-12-08, Etapa 8, item 7): só
// PDF, JPEG e PNG de verdade passam, seja qual for a extensão ou o tipo que
// o navegador declarou; e a Edge Function verificar-arquivo-documento recusa
// (e apaga, se recém-enviado) o arquivo cujo conteúdo não bate.
import { beforeAll, describe, expect, it, vi } from "vitest";
import { detectarTipoArquivo } from "../_shared/assinatura-arquivo.ts";
import { criarHandler, type DependenciasVerificar } from "../verificar-arquivo-documento/logica.ts";

beforeAll(() => {
  vi.stubGlobal("Deno", { env: { get: () => undefined } });
});

const bytes = (...partes: (number[] | string)[]) =>
  new Uint8Array(
    partes.flatMap((p) => (typeof p === "string" ? [...new TextEncoder().encode(p)] : p)),
  );

const PDF = bytes("%PDF-1.7\n%âãÏÓ\n1 0 obj");
const PNG = bytes([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a], "IHDR");
const JPEG = bytes([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10], "JFIF");
const HTML = bytes("<!DOCTYPE html><html><script>alert(1)</script></html>");
const SCRIPT = bytes("<script>fetch('https://exemplo.test')</script>");
const TEXTO = bytes("isto nao e um pdf");

describe("detectarTipoArquivo", () => {
  it("reconhece PDF, PNG e JPEG pelos primeiros bytes", () => {
    expect(detectarTipoArquivo(PDF)).toBe("pdf");
    expect(detectarTipoArquivo(PNG)).toBe("png");
    expect(detectarTipoArquivo(JPEG)).toBe("jpeg");
  });

  it("recusa HTML, script, texto, vazio e assinaturas incompletas", () => {
    for (const b of [
      HTML,
      SCRIPT,
      TEXTO,
      new Uint8Array(),
      bytes("%PDF"),
      bytes([0x89, 0x50, 0x4e]),
      bytes([0xff, 0xd8]),
      bytes(" %PDF-1.4"),
    ]) {
      expect(detectarTipoArquivo(b)).toBeNull();
    }
  });
});

const ALUNO = "10000000-0000-4000-8000-000000000001";
const ORIGEM = "https://sistema-hidro-monsenhor-demo.vercel.app";
const AGORA = Date.parse("2026-12-08T12:00:00Z");

type Objeto = { conteudo: Uint8Array; id: string; criadoEm: string; acessivel?: boolean };

function falso(objetos: Record<string, Objeto>) {
  const registrados: { caminho: string; tipo: string; objetoId: string }[] = [];
  const removidos: string[] = [];
  const deps: DependenciasVerificar = {
    agora: () => AGORA,
    infoObjeto: vi.fn(async (caminho: string) =>
      objetos[caminho] ? { id: objetos[caminho].id, criadoEm: objetos[caminho].criadoEm } : null,
    ),
    baixarComoChamador: vi.fn(async (_auth: string, caminho: string) => {
      const o = objetos[caminho];
      return o && o.acessivel !== false ? o.conteudo : null;
    }),
    registrarVerificado: vi.fn(async (caminho: string, tipo: string, objetoId: string) => {
      registrados.push({ caminho, tipo, objetoId });
      return { error: null };
    }),
    removerArquivo: vi.fn(async (caminho: string) => {
      removidos.push(caminho);
    }),
  };
  return { deps, registrados, removidos };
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

const recente = new Date(AGORA - 60_000).toISOString();
const antigo = new Date(AGORA - 3 * 24 * 3600_000).toISOString();

describe("verificar-arquivo-documento", () => {
  it("registra PDF, PNG e JPEG válidos com o id do objeto", async () => {
    const { deps, registrados, removidos } = falso({
      [`${ALUNO}/atestado-1.pdf`]: { conteudo: PDF, id: "obj-1", criadoEm: recente },
      [`${ALUNO}/par_q-2.png`]: { conteudo: PNG, id: "obj-2", criadoEm: recente },
      [`${ALUNO}/par_q-3.jpg`]: { conteudo: JPEG, id: "obj-3", criadoEm: recente },
    });
    const r = await criarHandler(deps)(
      requisicao({
        caminhos: [`${ALUNO}/atestado-1.pdf`, `${ALUNO}/par_q-2.png`, `${ALUNO}/par_q-3.jpg`],
      }),
    );
    expect(r.status).toBe(200);
    expect(await r.json()).toEqual({ ok: true });
    expect(registrados).toEqual([
      { caminho: `${ALUNO}/atestado-1.pdf`, tipo: "pdf", objetoId: "obj-1" },
      { caminho: `${ALUNO}/par_q-2.png`, tipo: "png", objetoId: "obj-2" },
      { caminho: `${ALUNO}/par_q-3.jpg`, tipo: "jpeg", objetoId: "obj-3" },
    ]);
    expect(removidos).toEqual([]);
  });

  it("recusa .pdf e .jpg com HTML/script, não registra e apaga o recém-enviado", async () => {
    const { deps, registrados, removidos } = falso({
      [`${ALUNO}/atestado-1.pdf`]: { conteudo: HTML, id: "obj-1", criadoEm: recente },
      [`${ALUNO}/atestado-2.jpg`]: { conteudo: SCRIPT, id: "obj-2", criadoEm: recente },
    });
    const r = await criarHandler(deps)(
      requisicao({ caminhos: [`${ALUNO}/atestado-1.pdf`, `${ALUNO}/atestado-2.jpg`] }),
    );
    expect(r.status).toBe(422);
    expect(await r.json()).toEqual({
      ok: false,
      erro: "O arquivo não é um PDF, JPG ou PNG válido.",
    });
    expect(registrados).toEqual([]);
    expect(removidos).toEqual([`${ALUNO}/atestado-1.pdf`, `${ALUNO}/atestado-2.jpg`]);
  });

  it("recusa conteúdo válido com extensão de outro tipo", async () => {
    const { deps, registrados } = falso({
      [`${ALUNO}/atestado-1.pdf`]: { conteudo: PNG, id: "obj-1", criadoEm: recente },
    });
    const r = await criarHandler(deps)(requisicao({ caminhos: [`${ALUNO}/atestado-1.pdf`] }));
    expect(r.status).toBe(422);
    expect(registrados).toEqual([]);
  });

  it("não apaga arquivo antigo inválido (só recusa)", async () => {
    const { deps, removidos } = falso({
      [`${ALUNO}/antigo.pdf`]: { conteudo: TEXTO, id: "obj-1", criadoEm: antigo },
    });
    const r = await criarHandler(deps)(requisicao({ caminhos: [`${ALUNO}/antigo.pdf`] }));
    expect(r.status).toBe(422);
    expect(removidos).toEqual([]);
  });

  it("arquivo que o chamador não pode ler: 403, sem registrar nem apagar", async () => {
    const { deps, registrados, removidos } = falso({
      [`${ALUNO}/atestado-1.pdf`]: {
        conteudo: HTML,
        id: "obj-1",
        criadoEm: recente,
        acessivel: false,
      },
    });
    const r = await criarHandler(deps)(requisicao({ caminhos: [`${ALUNO}/atestado-1.pdf`] }));
    expect(r.status).toBe(403);
    expect(await r.json()).toEqual({ ok: false, erro: "Arquivo não encontrado." });
    expect(registrados).toEqual([]);
    expect(removidos).toEqual([]);
  });

  it("valida entrada: 401 sem token, 400 para caminhos fora do formato", async () => {
    const { deps } = falso({});
    expect((await criarHandler(deps)(requisicao({ caminhos: [] }, false))).status).toBe(401);
    for (const caminhos of [
      [],
      "x",
      [`${ALUNO}/../outro/a.pdf`],
      ["outro-formato/a.pdf"],
      [`${ALUNO}/sub/a.pdf`],
      Array.from({ length: 11 }, (_, i) => `${ALUNO}/a-${i}.pdf`),
    ]) {
      const r = await criarHandler(deps)(requisicao({ caminhos }));
      expect(r.status).toBe(400);
    }
    expect(deps.baixarComoChamador).not.toHaveBeenCalled();
  });
});
