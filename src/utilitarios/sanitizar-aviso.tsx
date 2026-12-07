import DOMPurify from "dompurify";

export function pareceHtml(valor: string) {
  return /<\/?[a-z][\s\S]*>/i.test(valor);
}

export function escaparHtml(valor: string) {
  return valor
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#039;");
}

export function textoSimplesParaHtml(texto: string) {
  return texto
    .split(/\n{2,}/)
    .map((paragrafo) => {
      const conteudo = escaparHtml(paragrafo.trim()).replace(/\n/g, "<br />");
      return conteudo ? `<p>${conteudo}</p>` : "";
    })
    .join("");
}

// Tags que o editor de avisos produz. Nenhum atributo é permitido (nem
// style, href ou on*), então não há como carregar script ou URL.
const TAGS_PERMITIDAS = ["p", "div", "br", "strong", "b", "em", "i", "u", "ul", "ol", "li"];

// Sanitiza com DOMPurify (o filtro feito à mão anterior reconstruía <b>/<i>
// via innerHTML no documento real e deixava passar <b><img onerror>).
// No servidor não há DOM para sanitizar: devolve vazio, nunca o HTML cru;
// o conteúdo aparece quando o cliente hidrata.
export function sanitizarHtmlAviso(html?: string | null) {
  if (!html) return "";
  if (typeof window === "undefined") return "";

  const entrada = pareceHtml(html) ? html : textoSimplesParaHtml(html);
  const fragmento = DOMPurify.sanitize(entrada, {
    ALLOWED_TAGS: TAGS_PERMITIDAS,
    ALLOWED_ATTR: [],
    ALLOW_DATA_ATTR: false,
    ALLOW_ARIA_ATTR: false,
    KEEP_CONTENT: true,
    RETURN_DOM_FRAGMENT: true,
  });
  if (!fragmento) return "";

  // Normaliza <b>/<i> para <strong>/<em> movendo os nós já sanitizados
  // (sem reinterpretar HTML).
  fragmento.querySelectorAll("b, i").forEach((elemento) => {
    const novo = document.createElement(elemento.tagName === "B" ? "strong" : "em");
    novo.append(...Array.from(elemento.childNodes));
    elemento.replaceWith(novo);
  });

  const recipiente = document.createElement("div");
  recipiente.append(fragmento);
  return recipiente.innerHTML;
}

export function textoPlanoAviso(html?: string | null) {
  if (!html) return "";
  if (typeof window === "undefined") {
    return html
      .replace(/<[^>]*>/g, " ")
      .replace(/\s+/g, " ")
      .trim();
  }
  const div = document.createElement("div");
  div.innerHTML = sanitizarHtmlAviso(html);
  div.querySelectorAll("p, div, li").forEach((elemento) => {
    elemento.append(" ");
  });
  return (div.textContent ?? "").replace(/\s+/g, " ").trim();
}

export function AvisoMensagemHtml({
  mensagem,
  className = "",
}: {
  mensagem: string;
  className?: string;
}) {
  return (
    <div
      className={`space-y-2 whitespace-normal text-sm leading-relaxed [&_div]:mb-2 [&_em]:italic [&_li]:ml-4 [&_ol]:list-decimal [&_ol]:pl-4 [&_p]:mb-2 [&_strong]:font-semibold [&_u]:underline [&_ul]:list-disc [&_ul]:pl-4 ${className}`}
      dangerouslySetInnerHTML={{ __html: sanitizarHtmlAviso(mensagem) }}
    />
  );
}
