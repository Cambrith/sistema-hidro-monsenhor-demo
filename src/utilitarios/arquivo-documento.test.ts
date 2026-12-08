// @vitest-environment node
//
// Conferência no navegador antes do envio (auditoria 2026-12-08, Etapa 8):
// o tipo vem dos magic bytes, não do nome nem do tipo declarado.
import { describe, expect, it } from "vitest";
import { identificarArquivoDocumento } from "./arquivo-documento";

const arquivo = (conteudo: (number[] | string)[], nome: string, tipo: string) =>
  new File(
    conteudo.map((p) => (typeof p === "string" ? p : new Uint8Array(p))),
    nome,
    { type: tipo },
  );

describe("identificarArquivoDocumento", () => {
  it("aceita PDF, PNG e JPEG reais e deriva extensão e tipo do conteúdo", async () => {
    expect(
      await identificarArquivoDocumento(arquivo(["%PDF-1.4\n"], "a.PDF", "application/pdf")),
    ).toEqual({
      tipo: "pdf",
      extensao: "pdf",
      mime: "application/pdf",
    });
    expect(
      await identificarArquivoDocumento(
        arquivo([[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]], "foto.jpeg", "image/jpeg"),
      ),
    ).toEqual({ tipo: "png", extensao: "png", mime: "image/png" });
    expect(
      await identificarArquivoDocumento(arquivo([[0xff, 0xd8, 0xff, 0xe1]], "foto", "")),
    ).toEqual({ tipo: "jpeg", extensao: "jpg", mime: "image/jpeg" });
  });

  it("recusa .pdf e .jpg com HTML, script ou texto", async () => {
    for (const f of [
      arquivo(["<!DOCTYPE html><html></html>"], "atestado.pdf", "application/pdf"),
      arquivo(["<script>alert(1)</script>"], "foto.jpg", "image/jpeg"),
      arquivo(["texto qualquer"], "parq.png", "image/png"),
      arquivo([], "vazio.pdf", "application/pdf"),
    ]) {
      expect(await identificarArquivoDocumento(f)).toBeNull();
    }
  });
});
