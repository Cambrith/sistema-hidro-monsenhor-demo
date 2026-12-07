import { describe, expect, it } from "vitest";
import { sanitizarHtmlAviso, textoPlanoAviso } from "./sanitizar-aviso";

const PERMITIDAS = new Set(["P", "DIV", "BR", "STRONG", "EM", "U", "UL", "OL", "LI"]);

// Confere a saída como o navegador a veria: só tags permitidas e nenhum
// atributo em elemento algum.
function conferirSaidaSegura(html: string) {
  const template = document.createElement("template");
  template.innerHTML = html;
  for (const elemento of Array.from(template.content.querySelectorAll("*"))) {
    expect(PERMITIDAS.has(elemento.tagName), `tag ${elemento.tagName}`).toBe(true);
    expect(elemento.attributes.length, `atributos em ${elemento.tagName}`).toBe(0);
  }
  expect(html).not.toMatch(/on[a-z]+\s*=/i);
  expect(html).not.toMatch(/javascript:/i);
}

const PAYLOADS = [
  "<b><img src=x onerror=alert(1)></b>",
  "<i><svg onload=alert(1)></i>",
  "<b><i><img src=x onerror=alert(1)></i></b>",
  "<i><b><svg><animate onbegin=alert(1) attributeName=x dur=1s></svg></b></i>",
  "<b><b><b><img src=x onerror=alert(1)></b></b></b>",
  "<p><b>ok</b><img src=x onerror=alert(1)></p>",
  "<b><details open ontoggle=alert(1)></b>",
  "<i><iframe srcdoc='<script>alert(1)</script>'></iframe></i>",
  "<b><math><mtext><table><mglyph><style><img src=x onerror=alert(1)></style></mglyph></table></mtext></math></b>",
  '<b><noscript><p title="</noscript><img src=x onerror=alert(1)>"></noscript></b>',
  '<div style="background:url(javascript:alert(1))" onclick=alert(1)>x</div>',
  '<a href="javascript:alert(1)">clique</a>',
  "<script>alert(1)</script><b>texto</b>",
  "<b><form><input autofocus onfocus=alert(1)></form></b>",
];

describe("sanitizarHtmlAviso", () => {
  it.each(PAYLOADS)("neutraliza %s", (payload) => {
    conferirSaidaSegura(sanitizarHtmlAviso(payload));
  });

  it("mantém a formatação permitida e converte b/i em strong/em", () => {
    expect(sanitizarHtmlAviso("<p><b>Atenção</b> <i>hoje</i> <u>às 8h</u></p>")).toBe(
      "<p><strong>Atenção</strong> <em>hoje</em> <u>às 8h</u></p>",
    );
    expect(sanitizarHtmlAviso("<ul><li>um</li><li>dois</li></ul>")).toBe(
      "<ul><li>um</li><li>dois</li></ul>",
    );
  });

  it("remove atributos de tags permitidas", () => {
    expect(sanitizarHtmlAviso('<p class="x" style="color:red" id="y">oi</p>')).toBe("<p>oi</p>");
  });

  it("preserva o texto de tags removidas", () => {
    expect(sanitizarHtmlAviso("<span>texto <a href='https://x'>link</a></span>")).toBe(
      "texto link",
    );
  });

  it("converte texto simples em parágrafos escapando HTML", () => {
    expect(sanitizarHtmlAviso("linha 1\nlinha 2\n\npara 2")).toBe(
      "<p>linha 1<br>linha 2</p><p>para 2</p>",
    );
    expect(sanitizarHtmlAviso("5 < 6 & 7 > 3")).toBe("<p>5 &lt; 6 &amp; 7 &gt; 3</p>");
  });

  it("entrada vazia vira string vazia", () => {
    expect(sanitizarHtmlAviso(null)).toBe("");
    expect(sanitizarHtmlAviso("")).toBe("");
  });

  it("não executa handler ao inserir a saída no documento", async () => {
    const marcador = globalThis as unknown as { __xss?: number };
    marcador.__xss = 0;
    const div = document.createElement("div");
    document.body.append(div);
    for (const payload of PAYLOADS) {
      div.innerHTML = sanitizarHtmlAviso(payload.replaceAll("alert(1)", "globalThis.__xss++"));
    }
    await new Promise((r) => setTimeout(r, 50));
    expect(marcador.__xss).toBe(0);
    div.remove();
  });
});

describe("textoPlanoAviso", () => {
  it("extrai só o texto, sem tags", () => {
    expect(textoPlanoAviso("<p><b>Aula</b> cancelada</p><img src=x onerror=alert(1)>")).toBe(
      "Aula cancelada",
    );
  });
});
