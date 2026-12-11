// src/utils/policyHtml.ts
//
// Policy documents are stored as a small, safe subset of HTML. The website
// renders that subset and both apps convert it to formatted text, so the
// editor must never save anything outside it — in particular the spans,
// inline styles and <div>s that Word / Google Docs put on the clipboard.
// Same tag list as the website's safePolicyHtml.

const ALLOWED = new Set([
  "H1", "H2", "H3", "H4", "P", "UL", "OL", "LI", "BR", "STRONG", "EM", "B", "I",
  "A", "BLOCKQUOTE", "TABLE", "THEAD", "TBODY", "TR", "TH", "TD",
]);
const DISCARD = new Set([
  "SCRIPT", "STYLE", "IFRAME", "OBJECT", "EMBED", "SVG", "MATH", "FORM",
  "INPUT", "BUTTON", "IMG", "VIDEO", "AUDIO", "LINK", "META", "BASE", "TITLE",
  "HEAD", "NOSCRIPT", "TEMPLATE",
]);
/** Block wrappers that should become paragraphs rather than vanish. */
const TO_PARAGRAPH = new Set(["DIV", "SECTION", "ARTICLE", "HEADER", "FOOTER", "MAIN"]);
const RENAME: Record<string, string> = { B: "strong", I: "em", H5: "h4", H6: "h4" };

const safeHref = (href: string | null): string | null => {
  if (!href) return null;
  try {
    const url = new URL(href, window.location.origin);
    return ["http:", "https:", "mailto:", "tel:"].includes(url.protocol) ? url.href : null;
  } catch {
    return null;
  }
};

/** Strip everything outside the policy subset; keep text and structure. */
export function sanitizePolicyHtml(html: string): string {
  const template = document.createElement("template");
  template.innerHTML = html;
  const root = template.content;

  // Deepest-first so replacing a parent never skips its children.
  const elements = Array.from(root.querySelectorAll("*")).reverse();
  for (const el of elements) {
    const tag = el.tagName;
    if (DISCARD.has(tag)) { el.remove(); continue; }
    const style = (el.getAttribute("style") || "").toLowerCase();
    // Google Docs wraps the whole clipboard in <b style="font-weight:normal">.
    if (tag === "B" && /font-weight:\s*(normal|400)/.test(style)) {
      el.replaceWith(...Array.from(el.childNodes));
      continue;
    }
    // …and marks real bold / italic with styled spans instead of tags.
    if (tag === "SPAN") {
      const bold = /font-weight:\s*(bold|[6-9]00)/.test(style);
      const italic = /font-style:\s*italic/.test(style);
      if (bold || italic) {
        let inner: Node[] = Array.from(el.childNodes);
        for (const wrap of [italic && "em", bold && "strong"].filter(Boolean) as string[]) {
          const w = document.createElement(wrap);
          w.append(...inner);
          inner = [w];
        }
        el.replaceWith(...inner);
        continue;
      }
    }
    if (RENAME[tag] || TO_PARAGRAPH.has(tag)) {
      const target = RENAME[tag] || (el.querySelector("p,h1,h2,h3,h4,ul,ol,table") ? null : "p");
      if (!target) { el.replaceWith(...Array.from(el.childNodes)); continue; }
      const next = document.createElement(target);
      next.append(...Array.from(el.childNodes));
      el.replaceWith(next);
      continue;
    }
    if (!ALLOWED.has(tag)) { el.replaceWith(...Array.from(el.childNodes)); continue; }

    const href = tag === "A" ? safeHref(el.getAttribute("href")) : null;
    for (const attr of Array.from(el.attributes)) el.removeAttribute(attr.name);
    if (tag === "A") {
      if (href) el.setAttribute("href", href);
      else el.replaceWith(...Array.from(el.childNodes));
    }
  }

  // Drop empty paragraphs / headings left behind by pasted spacing.
  for (const el of Array.from(root.querySelectorAll("p,h1,h2,h3,h4,li"))) {
    if (!el.textContent?.trim() && !el.querySelector("br,table")) el.remove();
  }
  return template.innerHTML.replace(/&nbsp;/g, " ").trim();
}

const escapeHtml = (s: string) =>
  s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

export const looksLikeHtml = (s: string) => /<\s*(p|h[1-6]|ul|ol|li|table|br|strong|em|b|i|a|div)\b/i.test(s);

/**
 * Older documents were saved as plain text. Turn blank-line separated blocks
 * into paragraphs (and "- " / "• " lines into bullets) so they open cleanly in
 * the visual editor.
 */
export function plainTextToHtml(text: string): string {
  return text
    .replace(/\r\n/g, "\n")
    .split(/\n\s*\n/)
    .map((block) => block.trim())
    .filter(Boolean)
    .map((block) => {
      const lines = block.split("\n").map((l) => l.trim());
      if (lines.every((l) => /^([-•*]|\d+[.)])\s+/.test(l))) {
        const ordered = /^\d/.test(lines[0]);
        const items = lines
          .map((l) => `<li>${escapeHtml(l.replace(/^([-•*]|\d+[.)])\s+/, ""))}</li>`)
          .join("");
        return ordered ? `<ol>${items}</ol>` : `<ul>${items}</ul>`;
      }
      return `<p>${lines.map(escapeHtml).join("<br>")}</p>`;
    })
    .join("\n");
}

export const toEditableHtml = (stored: string) =>
  looksLikeHtml(stored) ? sanitizePolicyHtml(stored) : plainTextToHtml(stored);

/** Readable character count (what the website's 400-char floor measures). */
export const policyTextLength = (html: string) =>
  html.replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim().length;

/** Light pretty-print so the HTML source view is readable. */
export const formatPolicyHtml = (html: string) =>
  html
    .replace(/>\s+</g, "><")
    .replace(/<(h[1-4]|p|ul|ol|table|blockquote)>/g, "\n<$1>")
    .replace(/<(li|tr|thead|tbody)>/g, "\n  <$1>")
    .trim();
