import { languageMenu, asset } from "./page.ts";
import {
  LEGAL_DOCUMENTS,
  getSiteCopy,
  getLegalCopy,
  type LegalDocument,
} from "./locales/index.ts";
import { repo } from "./release.ts";

export const documents = LEGAL_DOCUMENTS;

export function legal(locale: string, kind: LegalDocument) {
  const t = getSiteCopy(locale);
  const doc = getLegalCopy(locale)[kind];
  const other: LegalDocument = kind === "terms" ? "privacy" : "terms";
  const logo = `<picture><source media="(prefers-color-scheme:dark)" srcset="${asset("icon-dark.png")}"><img src="${asset("icon-light.png")}" alt="" width="24" height="24"></picture><span>QuanPaste</span>`;

  const sectionsHtml = doc.sections
    .map(
      (s) =>
        `<section class="legal-sec"><h2>${s.title}</h2>${s.blocks
          .map((b) =>
            b.type === "p"
              ? `<p>${b.html}</p>`
              : `<ul>${b.items.map((item) => `<li>${item}</li>`).join("")}</ul>`,
          )
          .join("")}</section>`,
    )
    .join("");

  return `<header class="menubar"><div class="menubar-inner"><div class="mb-left"><a class="brand" href="./">${logo}</a></div><div class="mb-right">${languageMenu(locale, "../", kind + ".html")}</div></div></header>
<main class="legal">
  <h1>${t[kind]}</h1>
  <p class="legal-meta">${doc.meta}</p>
  <p class="legal-lead">${doc.lead}</p>
  ${sectionsHtml}
</main>
<footer class="site-footer site-footer-compact"><div class="sheet footer-bottom"><div class="footer-compact-brand"><a class="brand" href="./">${logo}</a><span>© 2026 bobmaster</span></div><div class="footer-links"><a href="./">${t.footer.home}</a><a href="${repo}">${t.footer.github}</a><a href="${other}.html">${t[other]}</a></div></div></footer>`;
}
