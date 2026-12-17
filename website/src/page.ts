import { readFileSync } from "node:fs";
import { LOCALE_META, getMeta, getSiteCopy } from "./locales/index.ts";
import { repo, dmg } from "./release.ts";
import { W, H } from "./workbench.ts";

function icon(name: string) {
  return readFileSync(
    "node_modules/lucide-static/icons/" + name + ".svg",
    "utf8",
  ).replace("<svg", '<svg aria-hidden="true"');
}

export const asset = (file: string) => "/app/" + file;

const logo = `<picture><source media="(prefers-color-scheme:dark)" srcset="${asset("icon-dark.png")}"><img src="${asset("icon-light.png")}" alt="" width="24" height="24"></picture><span>QuanPaste</span>`;

export function languageMenu(locale: string, base: string, file = "") {
  const current = getMeta(locale);
  return `<details class="lang"><summary aria-label="Language">${icon("globe")}<span>${current.shortLabel}</span>${icon("chevron-down")}</summary><div class="lang-pop">${LOCALE_META.map((m) => `<a lang="${m.code}" href="${base}${m.code}/${file}" data-lang="${m.code}">${m.nativeName}</a>`).join("")}</div></details>`;
}

const SWATCH_PRESETS = [
  { hex: "#2354F5", rgb: "rgb(35, 84, 245)", hsl: "hsl(226, 91%, 55%)", name: "Optical Cobalt" },
  { hex: "#E04622", rgb: "rgb(224, 70, 34)", hsl: "hsl(11, 76%, 51%)", name: "Markup Ink" },
  { hex: "#0F766E", rgb: "rgb(15, 118, 110)", hsl: "hsl(175, 77%, 26%)", name: "Pine Matte" },
  { hex: "#1B1D24", rgb: "rgb(27, 29, 36)", hsl: "hsl(227, 14%, 12%)", name: "HUD Slate" },
];

const CLI_SNIPPET = `bin="/Applications/QuanPaste.app/Contents/MacOS/QuanPaste"
"$bin" capture --scroll --output page.png
"$bin" pin --file mockup.png
"$bin" color --format hex
"$bin" ocr --file receipt.png
"$bin" history --search "invoice"`;

export function page(locale: string, v: string, base: string) {
  const t = getSiteCopy(locale);
  const navIds = ["workbench", "specimens", "gallery", "reference", "install"];
  const toolIcons = [
    "scan",
    "square",
    "arrow-up-right",
    "hash",
    "rectangle-horizontal",
    "scan-search",
    "undo-2",
    "pin",
    "download",
    "rotate-ccw",
  ];

  const downloadBtn = `<a class="btn primary" href="${dmg(v)}">${icon("download")}<span>${t.download}</span><kbd>v${v}</kbd></a>`;

  return `
<header class="menubar">
  <div class="menubar-inner">
    <div class="mb-left">
      <a class="brand" href="#">${logo}</a>
      <nav aria-label="Primary">
        ${navIds.map((id, j) => `<a href="#${id}">${t.nav[j]}</a>`).join("")}
      </nav>
    </div>
    <div class="mb-right">
      <button type="button" class="mb-tool" id="mb-capture" title="${t.menu.capture} (⌥A)">${icon("scan")}<span>${t.menu.capture}</span><kbd>⌥A</kbd></button>
      <button type="button" class="mb-tool" id="mb-color" aria-expanded="false" aria-controls="color-popover" title="${t.menu.color} (⌥C)">${icon("pipette")}<span>${t.menu.color}</span><kbd>⌥C</kbd></button>
      <button type="button" class="mb-tool" id="mb-pins" title="${t.menu.pins} (⌥H)">${icon("layers")}<span>${t.menu.pins}</span><b id="pin-count">0</b></button>
      <span class="mb-sep" aria-hidden="true"></span>
      ${languageMenu(locale, base)}
      <a class="mb-dl" href="${dmg(v)}">${icon("download")}<span>${t.menu.download}</span></a>
    </div>
  </div>
</header>

<div id="color-popover" class="color-pop" hidden role="region" aria-label="${t.eyedropper.title}">
  <div class="color-pop-head">
    <strong>${icon("pipette")}${t.eyedropper.title}</strong>
    <button type="button" id="color-close" aria-label="${t.close}">${icon("x")}</button>
  </div>
  <div class="color-swatches">
    ${SWATCH_PRESETS.map((s, idx) => `<button type="button" class="swatch-dot" data-swatch-idx="${idx}" data-hex="${s.hex}" data-rgb="${s.rgb}" data-hsl="${s.hsl}" data-name="${s.name}" style="--sw:${s.hex}" aria-pressed="${idx === 0}">${s.hex}</button>`).join("")}
  </div>
  <div class="color-readout">
    <div class="color-preview" id="color-preview" style="background:${SWATCH_PRESETS[0].hex}"></div>
    <div class="color-meta">
      <code id="color-value">${SWATCH_PRESETS[0].hex}</code>
      <div class="color-formats" role="group">
        <button type="button" data-fmt="hex" aria-pressed="true">HEX</button>
        <button type="button" data-fmt="rgb" aria-pressed="false">RGB</button>
        <button type="button" data-fmt="hsl" aria-pressed="false">HSL</button>
      </div>
    </div>
  </div>
  <div class="color-actions">
    <button type="button" class="mini-btn" id="color-copy">${icon("copy")}<span>${t.eyedropper.copy}</span></button>
    <button type="button" class="mini-btn accent" id="color-pin">${icon("pin")}<span>${t.eyedropper.pin}</span></button>
  </div>
</div>

<main>
  <section class="hero" id="workbench">
    <div class="sheet">
      <div class="hero-top">
        <div class="hero-title-col">
          <p class="colophon">${t.colophon}</p>
          <h1>${t.title[0]}<br>${t.title[1]}</h1>
        </div>
        <div class="hero-copy-col">
          <p class="lead">${t.desc}</p>
          <div class="hero-actions">
            ${downloadBtn}
            <button type="button" class="btn ghost" id="try">${icon("scan")}<span>${t.try}</span></button>
          </div>
          <div class="hero-foot">
            <span>${t.free}</span>
            <span>·</span>
            <span>${t.offline}</span>
            <span>·</span>
            <a href="${dmg(v)}.sha256">${t.checksum}</a>
          </div>
        </div>
      </div>

      <div class="desk" aria-label="${t.demo}">
        <div class="desk-bar">
          <span class="desk-fig">${t.stageLabel}</span>
          <div class="snap-group" role="group" aria-label="${t.snapLabel}">
            <span class="snap-title">${t.snapLabel}</span>
            ${t.snaps.map((label, idx) => `<button type="button" class="snap-btn" data-snap="${idx}" aria-pressed="${idx === 1}">${label}</button>`).join("")}
          </div>
        </div>

        <div class="stage-frame">
          <span class="reg tl" aria-hidden="true"></span>
          <span class="reg tr" aria-hidden="true"></span>
          <span class="reg bl" aria-hidden="true"></span>
          <span class="reg br" aria-hidden="true"></span>

          <div class="screen">
            <canvas id="specimen" width="${W}" height="${H}" aria-label="${t.canvas.winTitle}"></canvas>
            <svg class="shade" viewBox="0 0 ${W} ${H}" aria-hidden="true"><path fill-rule="evenodd"/></svg>
            <div class="selection" tabindex="0" aria-label="${t.demo}">
              <output id="dims">1088 × 676</output>
              ${["nw", "n", "ne", "e", "se", "s", "sw", "w"]
                .map(
                  (d) =>
                    `<button type="button" class="handle ${d}" data-dir="${d}" aria-label="${t.tools[0]} ${d}" aria-keyshortcuts="ArrowLeft ArrowRight ArrowUp ArrowDown"></button>`,
                )
                .join("")}
            </div>
          </div>
        </div>

        <div class="desk-controls">
          <div class="toolbar" role="group" aria-label="${t.demo}">
            ${toolIcons
              .map(
                (ic, j) =>
                  `<button type="button" data-tool="${j}" aria-label="${t.tools[j]}" title="${t.tools[j]}">${icon(ic)}</button>`,
              )
              .join("")}
          </div>
          <div class="hint-row">
            <span class="hint-text" aria-live="polite">${t.hints[0]}</span>
            <button type="button" class="redact-all-btn" id="redact-all" hidden>${icon("check")}<span>${t.redactAll}</span></button>
          </div>
        </div>
      </div>
    </div>
  </section>

  <section class="specimens" id="specimens">
    <div class="sheet">
      <div class="section-head">
        <h2>${t.specimensHead}</h2>
        <p>${t.specimensSub}</p>
      </div>

      <!-- PLATE 01: Vertical Scroll-Stitch Lab -->
      <article class="plate plate-scroll">
        <div class="plate-info">
          <span class="plate-idx">${t.scrollLab.index}</span>
          <p class="plate-tag">${t.scrollLab.tag}</p>
          <h3>${t.scrollLab.title}</h3>
          <p class="plate-body">${t.scrollLab.body}</p>
          <div class="plate-actions">
            <button type="button" class="link-btn" data-shot="${base}app/scroll-capture.gif" data-title="${t.scrollLab.tag}">${icon("play")}<span>${t.scrollLab.realBtn}</span></button>
          </div>
        </div>

        <div class="scroll-lab">
          <div class="scroll-controls">
            <button type="button" class="lab-btn primary" id="scroll-auto">${icon("play")}<span>${t.scrollLab.autoBtn}</span></button>
            <button type="button" class="lab-btn" id="scroll-undo" disabled>${icon("undo-2")}<span>${t.scrollLab.undoBtn}</span></button>
            <button type="button" class="lab-btn" id="scroll-reset">${icon("rotate-ccw")}<span>${t.scrollLab.resetBtn}</span></button>
            <span class="scroll-badge" id="scroll-status">${t.scrollLab.modeIdle}</span>
          </div>

          <div class="scroll-rig">
            <div class="scroll-source">
              <div class="mini-winbar"><i></i><i></i><i></i><span>${t.scrollLab.docHeader}</span></div>
              <div class="scroll-viewport" id="scroll-viewport" tabindex="0">
                ${t.scrollLab.entries
                  .map(
                    (e, idx) =>
                      `<div class="log-entry" data-entry="${idx}"><div class="log-meta"><b>${e.ver}</b><span>${e.tag}</span></div><p>${e.text}</p></div>`,
                  )
                  .join("")}
              </div>
            </div>

            <div class="scroll-tail">
              <div class="tail-head">
                <span>${t.scrollLab.tailTitle}</span>
                <code id="stitch-px">420 px</code>
              </div>
              <div class="tail-strip" id="tail-strip"></div>
            </div>
          </div>
        </div>
      </article>

      <!-- PLATE 02 & 03: Two-Column Architectural Split -->
      <div class="plate-split">
        <article class="plate plate-redact">
          <div class="plate-info">
            <span class="plate-idx">${t.redactLab.index}</span>
            <p class="plate-tag">${t.redactLab.tag}</p>
            <h3>${t.redactLab.title}</h3>
            <p class="plate-body">${t.redactLab.body}</p>
          </div>

          <div class="redact-lab">
            <div class="cat-pills" role="group" aria-label="${t.redactLab.tag}">
              ${t.redactLab.cats
                .map(
                  (c, idx) =>
                    `<button type="button" class="cat-pill" data-cat="${idx}" aria-pressed="true">${c}</button>`,
                )
                .join("")}
            </div>
            <div class="compare" style="--pos:52%">
              <canvas id="cmp-after" width="524" height="458"></canvas>
              <canvas id="cmp-before" width="524" height="458"></canvas>
              <span class="cmp-label left">${t.redactLab.after}</span>
              <span class="cmp-label right">${t.redactLab.before}</span>
              <i class="cmp-bar" aria-hidden="true">${icon("move-horizontal")}</i>
              <input id="cmp-slider" type="range" min="0" max="100" value="52" aria-label="${t.redactLab.sliderLabel}">
            </div>
            <div class="plate-foot">
              <button type="button" class="link-btn" data-shot="${base}app/sensitive-redaction.gif" data-title="${t.redactLab.tag}">${icon("play")}<span>${t.redactLab.realBtn}</span></button>
            </div>
          </div>
        </article>

        <article class="plate plate-pins">
          <div class="plate-info">
            <span class="plate-idx">${t.pinLab.index}</span>
            <p class="plate-tag">${t.pinLab.tag}</p>
            <h3>${t.pinLab.title}</h3>
            <p class="plate-body">${t.pinLab.body}</p>
          </div>

          <div class="pins-lab">
            <div class="code-card">
              <div class="mini-winbar dark"><i></i><i></i><i></i><span>FrameStyle.swift</span><button type="button" class="inline-pin-btn" id="pin-code-btn">${icon("pin")}<span>${t.pinLab.pinCodeBtn}</span></button></div>
              <pre id="code-snippet"><span>let</span> config = FrameStyle(
  radius: 16,
  border: 0,
  shadow: true
)</pre>
            </div>

            <div class="swatch-deck">
              <p class="deck-hint">${t.pinLab.pinSwatchHint}</p>
              <div class="deck-grid">
                ${SWATCH_PRESETS.slice(0, 3)
                  .map(
                    (s) =>
                      `<button type="button" class="deck-swatch" data-pin-swatch="${s.hex}" data-rgb="${s.rgb}" data-hsl="${s.hsl}" data-name="${s.name}" style="--sw:${s.hex}"><b>${s.hex}</b><span>${s.rgb}</span><em>${icon("pin")}</em></button>`,
                  )
                  .join("")}
              </div>
            </div>

            <div class="plate-foot">
              <button type="button" class="link-btn" data-shot="${base}app/pin-desktop.png" data-title="${t.pinLab.tag}">${icon("expand")}<span>${t.pinLab.realBtn}</span></button>
            </div>
          </div>
        </article>
      </div>

      <!-- PLATE 04: Local SQLite + FTS5 History Drawer -->
      <article class="plate plate-history">
        <div class="plate-info">
          <span class="plate-idx">${t.historyLab.index}</span>
          <p class="plate-tag">${t.historyLab.tag}</p>
          <h3>${t.historyLab.title}</h3>
          <p class="plate-body">${t.historyLab.body}</p>
          <div class="plate-actions">
            <button type="button" class="link-btn" id="reopen-workbench">${icon("scan")}<span>${t.historyLab.reopen}</span></button>
          </div>
        </div>

        <div class="history-drawer">
          <label class="history-search">
            ${icon("search")}
            <input id="history-input" type="search" placeholder="${t.historyLab.placeholder}" aria-label="${t.historyLab.tag}">
            <kbd>⌘F</kbd>
          </label>
          <div class="history-list" id="history-list">
            ${t.historyLab.items
              .map(
                (item) =>
                  `<button type="button" class="hist-row" data-action="${item.action}" data-ocr="${item.ocr.replace(/"/g, "&quot;")}" data-preview="${item.preview.replace(/"/g, "&quot;")}">
                    <span class="hist-title">${item.title}</span>
                    <span class="hist-preview">${item.preview}</span>
                    <code class="hist-meta">${item.meta}</code>
                  </button>`,
              )
              .join("")}
            <p class="hist-empty" id="hist-empty" hidden>${t.historyLab.none}</p>
          </div>
          <div class="history-foot">${t.historyLab.storage}</div>
        </div>
      </article>
    </div>
  </section>

  <!-- PLATE 05: Darkroom Contact Sheet (Real App Assets) -->
  <section class="gallery" id="gallery">
    <div class="sheet">
      <div class="section-head">
        <div>
          <span class="plate-idx">${t.gallery.index}</span>
          <h2>${t.gallery.title}</h2>
        </div>
        <p>${t.gallery.sub}</p>
      </div>
      <div class="contact-sheet">
        ${t.gallery.frames
          .map(
            (f) => `<button type="button" class="proof-card" data-shot="${base}app/${f.file}" data-title="${f.title}">
              <div class="proof-head"><code>${f.code}</code>${icon("expand")}</div>
              <div class="proof-media"><img src="${base}app/${f.file}" alt="${f.title}"></div>
              <div class="proof-cap"><strong>${f.title}</strong><span>${f.desc}</span></div>
            </button>`,
          )
          .join("")}
      </div>
    </div>
  </section>

  <!-- PLATE 06: Keys, CLI & Apple Shortcuts -->
  <section class="reference" id="reference">
    <div class="sheet">
      <div class="section-head">
        <div>
          <span class="plate-idx">${t.ref.index}</span>
          <h2>${t.ref.title}</h2>
        </div>
      </div>

      <div class="ref-grid">
        <div class="ref-keys">
          <div class="tab-bar" role="tablist">
            <button type="button" role="tab" id="tab-global" aria-selected="true" aria-controls="panel-global">${t.ref.tabGlobal}</button>
            <button type="button" role="tab" id="tab-editor" aria-selected="false" aria-controls="panel-editor">${t.ref.tabEditor}</button>
          </div>
          <div id="panel-global" class="key-list" role="tabpanel" aria-labelledby="tab-global">
            ${t.ref.globalKeys.map((k) => `<div class="key-row"><span>${k.label}</span><kbd>${k.key}</kbd></div>`).join("")}
          </div>
          <div id="panel-editor" class="key-list" role="tabpanel" aria-labelledby="tab-editor" hidden>
            ${t.ref.editorKeys.map((k) => `<div class="key-row"><span>${k.label}</span><kbd>${k.key}</kbd></div>`).join("")}
          </div>
        </div>

        <div class="ref-cli">
          <div class="cli-card">
            <div class="cli-head">
              <strong>${icon("terminal")}<span>${t.ref.cliTitle}</span></strong>
              <button type="button" class="mini-btn" id="copy-cli" data-copied="${t.ref.cliCopied}">${icon("copy")}<span>${t.ref.cliCopy}</span></button>
            </div>
            <pre id="cli-code">${CLI_SNIPPET}</pre>
            <p class="cli-exit">${t.ref.cliExit}</p>
          </div>

          <div class="shortcuts-card">
            <strong>${icon("command")}<span>${t.ref.shortcutsTitle}</span></strong>
            <div class="sc-grid">
              ${t.ref.shortcuts.map((s) => `<div class="sc-item"><b>${s.name}</b><span>${s.io}</span></div>`).join("")}
            </div>
          </div>
        </div>
      </div>
    </div>
  </section>

  <!-- PLATE 07: Install, Permissions & Download Ledger -->
  <section class="install" id="install">
    <div class="sheet">
      <div class="install-grid">
        <div class="install-steps">
          <span class="plate-idx">${t.install.index}</span>
          <h2>${t.install.title}</h2>
          <ol class="step-list">
            ${t.install.steps
              .map(
                (s) => `<li><code>${s.n}</code><div><strong>${s.head}</strong><p>${s.body}</p></div></li>`,
              )
              .join("")}
          </ol>
          <p class="privacy-note">${t.install.privacyBox}</p>
        </div>

        <div class="download-box">
          <div class="dl-head">
            <picture><source media="(prefers-color-scheme:dark)" srcset="${asset("icon-dark.png")}"><img src="${asset("icon-light.png")}" alt="" width="56" height="56"></picture>
            <div>
              <strong>QuanPaste v${v}</strong>
              <span>macOS 14+ · Apple Silicon (arm64)</span>
            </div>
          </div>
          ${downloadBtn}
          <div class="dl-verify">
            <code>shasum -a 256 -c QuanPaste-${v}-macos-arm64.dmg.sha256</code>
          </div>
          <div class="dl-links">
            <a href="${dmg(v)}.sha256">SHA-256</a>
            <a href="${repo}/releases/latest">${t.install.latest}</a>
            <a href="${repo}/blob/main/CHANGELOG.md">${t.install.changes}</a>
            <a href="${repo}/issues">${t.install.issues}</a>
          </div>
        </div>
      </div>
    </div>
  </section>
</main>

<footer class="site-footer">
  <div class="sheet">
    <div class="footer-top">
      <div class="footer-brand">
        <a class="brand" href="#">${logo}</a>
        <p>${t.footer.summary}</p>
        <code>v${v} · macOS 14+ · Apple Silicon</code>
      </div>
      <div class="footer-cols">
        <div class="footer-col">
          <h4>${t.footer.colProduct}</h4>
          <a href="${dmg(v)}">${t.footer.downloadDmg}</a>
          <a href="${repo}/releases/latest">${t.footer.releases}</a>
          <a href="${repo}/blob/main/CHANGELOG.md">${t.footer.changelog}</a>
        </div>
        <div class="footer-col">
          <h4>${t.footer.colProject}</h4>
          <a href="${repo}">${t.footer.github}</a>
          <a href="${repo}/issues">${t.footer.issues}</a>
          <a href="${repo}/blob/main/THIRD_PARTY_NOTICES.md">${t.footer.notices}</a>
        </div>
        <div class="footer-col">
          <h4>${t.footer.colLegal}</h4>
          <a href="${base}${locale}/privacy.html">${t.privacy}</a>
          <a href="${base}${locale}/terms.html">${t.terms}</a>
        </div>
      </div>
    </div>
    <div class="footer-bottom">
      <span>${t.footer.copyright} <a href="${repo}/blob/main/LICENSE">${t.footer.licenseWord}</a></span>
      <code>${t.footer.note}</code>
    </div>
  </div>
</footer>

<dialog id="lightbox">
  <form method="dialog" class="lb-head">
    <span id="lb-caption"></span>
    <button aria-label="${t.close}">${icon("x")}</button>
  </form>
  <img id="lb-img" alt="">
</dialog>

<div id="pin-layer" class="pin-layer" aria-live="polite"></div>
`;
}
