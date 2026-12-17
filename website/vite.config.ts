import { defineConfig, type Plugin } from "vite";
import { resolve } from "node:path";
import { mkdirSync, readdirSync, copyFileSync } from "node:fs";
import {
  languages,
  DEFAULT_LOCALE,
  getSiteCopy,
  type LegalDocument,
} from "./src/locales/index.ts";
import { documents, legal } from "./src/legal.ts";
import { page, asset } from "./src/page.ts";
import { version, fallback } from "./src/release.ts";

mkdirSync("public/app", { recursive: true });
copyFileSync(
  "node_modules/lucide-static/LICENSE",
  "public/app/lucide-license.txt",
);
for (const f of readdirSync("../docs/assets"))
  if (/\.(png|gif)$/.test(f))
    copyFileSync("../docs/assets/" + f, "public/app/" + f);

const MAIN_SHELL =
  '<!doctype html><html lang="LOCALE"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1"><!--head--><link rel="stylesheet" href="/src/style.css"></head><body><!--page--><script type="module" src="/src/main.ts"></script></body></html>';
const LEGAL_SHELL =
  '<!doctype html><html lang="LOCALE"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1"><!--head--><link rel="stylesheet" href="/src/style.css"></head><body><!--page--></body></html>';

type VirtualEntry = { locale: string; kind: "index" | LegalDocument };

const rootDir = resolve(".");
const virtualPages = new Map<string, VirtualEntry>();
const routeToVirtual = new Map<string, VirtualEntry>();

for (const locale of languages) {
  const indexEntry: VirtualEntry = { locale, kind: "index" };
  virtualPages.set(resolve(rootDir, locale, "index.html"), indexEntry);
  routeToVirtual.set(`/${locale}/`, indexEntry);
  routeToVirtual.set(`/${locale}/index.html`, indexEntry);

  for (const doc of documents) {
    const docEntry: VirtualEntry = { locale, kind: doc };
    virtualPages.set(resolve(rootDir, locale, `${doc}.html`), docEntry);
    routeToVirtual.set(`/${locale}/${doc}.html`, docEntry);
  }
}

function parseRoute(path: string): {
  locale: string;
  isRoot: boolean;
  kind: "index" | LegalDocument;
} {
  const clean = path.split(/[?#]/)[0];
  const locale = languages.find((l) => clean.includes("/" + l + "/"));
  const kind = documents.find((d) => clean.endsWith("/" + d + ".html"));
  return {
    locale: locale ?? DEFAULT_LOCALE,
    isRoot: !locale,
    kind: kind ?? "index",
  };
}

export default defineConfig(async ({ command }) => {
  const v =
    command === "build"
      ? await version(process.env.QUANPASTE_RELEASE)
      : fallback;
  const localizedPages: Plugin = {
    name: "localized-pages",
    resolveId(id) {
      if (virtualPages.has(id)) return id;
      const abs = resolve(rootDir, id.replace(/^\/+/, ""));
      if (virtualPages.has(abs)) return abs;
    },
    load(id) {
      const entry = virtualPages.get(id);
      if (!entry) return;
      return entry.kind === "index" ? MAIN_SHELL : LEGAL_SHELL;
    },
    configureServer(server) {
      server.middlewares.use(async (req, res, next) => {
        const rawUrl = req.url || "/";
        const pathname = rawUrl.split(/[?#]/)[0];
        // Redirect /en -> /en/ so relative paths resolve consistently
        if (languages.some((l) => pathname === `/${l}`)) {
          res.statusCode = 302;
          res.setHeader("Location", pathname + "/");
          res.end();
          return;
        }
        const entry = routeToVirtual.get(pathname);
        if (!entry) return next();
        const shell = entry.kind === "index" ? MAIN_SHELL : LEGAL_SHELL;
        const html = await server.transformIndexHtml(rawUrl, shell);
        res.statusCode = 200;
        res.setHeader("Content-Type", "text/html; charset=utf-8");
        res.end(html);
      });
    },
    transformIndexHtml: {
      order: "pre",
      handler(html, ctx) {
        const { locale, isRoot, kind } = parseRoute(ctx.path);
        const t = getSiteCopy(locale);

        if (kind !== "index") {
          return html
            .replace("LOCALE", locale)
            .replace(
              "<!--head-->",
              `<title>${t[kind]} — QuanPaste</title><link rel="icon" href="${asset("icon-light.png")}"><script type="module" src="/src/language.ts"></script>`,
            )
            .replace("<!--page-->", legal(locale, kind));
        }

        const base = isRoot ? "./" : "../";
        const alternates = languages
          .map(
            (l) =>
              `<link vite-ignore rel="alternate" hreflang="${l}" href="${base}${l}/">`,
          )
          .join("");
        const head = `<title>QuanPaste — ${t.intro}</title><meta name="description" content="${t.desc}"><link rel="icon" href="${asset("icon-light.png")}">${alternates}`;
        return html
          .replace(
            '<html lang="LOCALE">',
            `<html lang="${locale}"${isRoot ? " data-detect" : ""}>`,
          )
          .replace("<!--head-->", head)
          .replace("<!--page-->", page(locale, v, base));
      },
    },
  };
  return {
    base: "./",
    build: {
      rollupOptions: {
        input: [resolve(rootDir, "index.html"), ...virtualPages.keys()],
      },
    },
    plugins: [localizedPages],
  };
});
