import "./language";
import { getSiteCopy, detectLocale } from "./locales/index";
import {
  W,
  H,
  SNAP_REGIONS,
  SENSITIVE_BOXES,
  original,
  drawSpecimen,
  drawRedactionCompare,
  cropCanvas,
  clamp,
  resize,
  type Edit,
  type Point,
  type Mark,
  type SensitiveBox,
} from "./workbench";

const $ = <T extends HTMLElement = HTMLElement>(s: string) =>
  document.querySelector<T>(s)!;
const all = <T extends HTMLElement = HTMLElement>(s: string) =>
  Array.from(document.querySelectorAll<T>(s));

const t = getSiteCopy(document.documentElement.lang);

// Locale detection on root entry page
if (document.documentElement.hasAttribute("data-detect")) {
  let saved = "";
  try {
    saved = localStorage.getItem("language") || "";
  } catch {}
  const choice = detectLocale(navigator.languages, saved);
  location.replace("./" + choice + "/" + location.search + location.hash);
}

// ============================================================
// 1. INTERACTIVE CAPTURE WORKBENCH
// ============================================================
const canvas = $<HTMLCanvasElement>("#specimen");
const box = $(".selection");
const dims = $("#dims");
const shadePath = document.querySelector<SVGPathElement>(".shade path")!;
const tools = all<HTMLButtonElement>("[data-tool]");
const snapButtons = all<HTMLButtonElement>("[data-snap]");
const hintEl = $(".hint-text");
const redactAllBtn = $<HTMLButtonElement>("#redact-all");

let state: Edit = { ...original, marks: [] };
const undoStack: Edit[] = [];
const drawModes = ["crop", "rect", "arrow", "badge", "mask", "detect"] as const;
let mode = 0;

// Auto-detect sensitive review state
let reviewBoxes: SensitiveBox[] = [];
let reviewIndex = 0;

function isBoxAlreadyMasked(b: SensitiveBox, marks: Mark[]) {
  return marks.some(
    (m) =>
      m.tool === "mask" &&
      Math.min(m.from.x, m.to.x) <= b.x + 8 &&
      Math.max(m.from.x, m.to.x) >= b.r - 8 &&
      Math.min(m.from.y, m.to.y) <= b.y + 8 &&
      Math.max(m.from.y, m.to.y) >= b.b - 8,
  );
}

function activeSnapIndex(): number {
  return SNAP_REGIONS.findIndex(
    (reg) =>
      reg.x === state.x &&
      reg.y === state.y &&
      reg.r === state.r &&
      reg.b === state.b,
  );
}

function nextBadgeNumber(): number {
  let max = 0;
  for (const m of state.marks) {
    if (m.tool === "badge" && m.number && m.number > max) max = m.number;
  }
  return max + 1;
}

function renderWorkbench(previewState?: Edit) {
  const current = previewState || state;
  const { x, y, r, b } = current;
  Object.assign(box.style, {
    left: (x / W) * 100 + "%",
    top: (y / H) * 100 + "%",
    width: ((r - x) / W) * 100 + "%",
    height: ((b - y) / H) * 100 + "%",
  });
  shadePath.setAttribute(
    "d",
    `M0 0H${W}V${H}H0ZM${x} ${y}H${r}V${b}H${x}Z`,
  );
  dims.style.left = x > W * 0.68 ? "auto" : "0px";
  dims.style.right = x > W * 0.68 ? "0px" : "auto";
  dims.textContent = `${r - x} × ${b - y}`;

  tools[6].disabled = undoStack.length === 0;

  const snapIdx = activeSnapIndex();
  snapButtons.forEach((btn, idx) =>
    btn.setAttribute("aria-pressed", String(idx === snapIdx)),
  );

  redactAllBtn.hidden = reviewBoxes.length === 0;

  drawSpecimen(
    canvas,
    current,
    t.canvas,
    reviewBoxes.length > 0
      ? { boxes: reviewBoxes, activeIndex: reviewIndex }
      : undefined,
  );
}

function commit(next: Edit, customHint?: string) {
  undoStack.push(state);
  state = next;
  if (reviewBoxes.length > 0) {
    reviewBoxes = reviewBoxes.filter((b) => !isBoxAlreadyMasked(b, state.marks));
    if (reviewIndex >= reviewBoxes.length) reviewIndex = 0;
  }
  renderWorkbench();
  if (customHint) hintEl.textContent = customHint;
}

function selectTool(i: number) {
  mode = i;
  if (i !== 5) {
    reviewBoxes = [];
    reviewIndex = 0;
  }
  tools
    .slice(0, 6)
    .forEach((el, j) => el.setAttribute("aria-pressed", String(j === i)));
  box.classList.toggle("drawing", i >= 1 && i <= 4);
  box.classList.toggle("reviewing", i === 5);
  hintEl.textContent = t.hints[i] || t.hints[0];
  renderWorkbench();
}

function triggerAutoDetect() {
  const remaining = SENSITIVE_BOXES.filter(
    (b) => !isBoxAlreadyMasked(b, state.marks),
  );
  if (mode === 5 && reviewBoxes.length > 0) {
    redactAllRemaining();
    return;
  }
  if (remaining.length === 0) {
    selectTool(0);
    hintEl.textContent = t.redactedDone;
    return;
  }
  // Ensure selection includes the credentials area
  if (state.x > 230 || state.r < 586 || state.y > 298 || state.b < 552) {
    undoStack.push(state);
    state = { ...state, x: 56, y: 42, r: 1144, b: 718 };
  }
  mode = 5;
  reviewBoxes = remaining;
  reviewIndex = 0;
  tools
    .slice(0, 6)
    .forEach((el, j) => el.setAttribute("aria-pressed", String(j === 5)));
  box.classList.remove("drawing");
  box.classList.add("reviewing");
  hintEl.textContent = t.hints[5];
  renderWorkbench();
  box.focus({ preventScroll: true });
}

function redactReviewBox(index: number) {
  const target = reviewBoxes[index];
  if (!target) return;
  const mark: Mark = {
    tool: "mask",
    from: { x: target.x, y: target.y },
    to: { x: target.r, y: target.b },
  };
  commit({ ...state, marks: [...state.marks, mark] });
  if (reviewBoxes.length === 0) {
    selectTool(0);
    hintEl.textContent = t.redactedDone;
  }
}

function redactAllRemaining() {
  if (reviewBoxes.length === 0) return;
  const newMarks: Mark[] = reviewBoxes.map((b) => ({
    tool: "mask",
    from: { x: b.x, y: b.y },
    to: { x: b.r, y: b.b },
  }));
  reviewBoxes = [];
  reviewIndex = 0;
  commit({ ...state, marks: [...state.marks, ...newMarks] });
  selectTool(0);
  hintEl.textContent = t.redactedDone;
}

redactAllBtn.onclick = redactAllRemaining;

// Snap buttons
snapButtons.forEach((btn, idx) => {
  btn.onclick = () => {
    const reg = SNAP_REGIONS[idx];
    if (!reg) return;
    commit({ ...state, x: reg.x, y: reg.y, r: reg.r, b: reg.b });
  };
});

// Pointer drag helper
function bindDrag(
  el: HTMLElement,
  onStart: () => void,
  onMove: (dx: number, dy: number) => void,
  onEnd = () => {},
) {
  el.onpointerdown = (e) => {
    if (!e.isPrimary || e.button !== 0) return;
    e.stopPropagation();
    el.setPointerCapture(e.pointerId);
    onStart();
    el.onpointermove = (p) => {
      if (e.pointerId === p.pointerId)
        onMove(p.clientX - e.clientX, p.clientY - e.clientY);
    };
    el.onlostpointercapture = () => {
      el.onpointermove = null;
      onEnd();
    };
  };
}

function bindArrowKeys(
  el: HTMLElement,
  onStep: (dx: number, dy: number) => void,
) {
  el.addEventListener("keydown", (e) => {
    if (!e.key.startsWith("Arrow")) return;
    e.preventDefault();
    const step = e.shiftKey ? 1 : 10;
    onStep(
      e.key === "ArrowLeft" ? -step : e.key === "ArrowRight" ? step : 0,
      e.key === "ArrowUp" ? -step : e.key === "ArrowDown" ? step : 0,
    );
  });
}

for (const handle of all<HTMLButtonElement>(".handle")) {
  const dir = handle.dataset.dir!;
  let dragStart = state;
  bindDrag(
    handle,
    () => (dragStart = state),
    (dx, dy) => {
      state = resize(
        dragStart,
        dir,
        Math.round((dx * W) / canvas.clientWidth),
        Math.round((dy * H) / canvas.clientHeight),
      );
      renderWorkbench();
    },
    () => {
      if (state !== dragStart) {
        undoStack.push(dragStart);
        renderWorkbench();
      }
    },
  );
  bindArrowKeys(handle, (dx, dy) => commit(resize(state, dir, dx, dy)));
}

// Keyboard interactions when selection box is focused (Tab cycles regions or review boxes)
box.addEventListener("keydown", (e) => {
  if (e.key === "Tab" && !e.metaKey && !e.ctrlKey && !e.altKey) {
    if (reviewBoxes.length > 0) {
      e.preventDefault();
      reviewIndex =
        (reviewIndex + (e.shiftKey ? -1 : 1) + reviewBoxes.length) %
        reviewBoxes.length;
      renderWorkbench();
      return;
    }
    if (mode === 0) {
      e.preventDefault();
      const cur = activeSnapIndex();
      const nextIdx =
        (cur + (e.shiftKey ? -1 : 1) + SNAP_REGIONS.length) %
        SNAP_REGIONS.length;
      const reg = SNAP_REGIONS[nextIdx];
      commit({ ...state, x: reg.x, y: reg.y, r: reg.r, b: reg.b });
    }
  } else if (e.key === "Enter" && reviewBoxes.length > 0) {
    e.preventDefault();
    redactReviewBox(reviewIndex);
  }
});

function canvasPoint(e: PointerEvent): Point {
  const rect = canvas.getBoundingClientRect();
  return {
    x: clamp(
      Math.round(((e.clientX - rect.left) * W) / rect.width),
      state.r,
      state.x,
    ),
    y: clamp(
      Math.round(((e.clientY - rect.top) * H) / rect.height),
      state.b,
      state.y,
    ),
  };
}

box.onpointerdown = (e) => {
  if (e.target !== box || !e.isPrimary || e.button !== 0) return;

  // Clicking a highlighted sensitive box in review mode redacts it
  if (mode === 5 && reviewBoxes.length > 0) {
    const pt = canvasPoint(e);
    const hit = reviewBoxes.findIndex(
      (b) => pt.x >= b.x - 10 && pt.x <= b.r + 10 && pt.y >= b.y - 20 && pt.y <= b.b + 10,
    );
    if (hit >= 0) {
      redactReviewBox(hit);
    }
    return;
  }

  const tool = drawModes[mode];
  if (tool === "crop" || tool === "detect") return;

  const start = canvasPoint(e);

  // Numbered badge drops immediately on click
  if (tool === "badge") {
    const mark: Mark = {
      tool: "badge",
      from: start,
      to: start,
      number: nextBadgeNumber(),
    };
    commit({ ...state, marks: [...state.marks, mark] });
    return;
  }

  box.setPointerCapture(e.pointerId);
  box.onpointermove = (p) => {
    if (p.pointerId !== e.pointerId) return;
    const preview: Edit = {
      ...state,
      marks: [...state.marks, { tool, from: start, to: canvasPoint(p) }],
    };
    renderWorkbench(preview);
  };
  box.onpointerup = (p) => {
    if (p.pointerId !== e.pointerId) return;
    const end = canvasPoint(p);
    const w = Math.abs(start.x - end.x);
    const h = Math.abs(start.y - end.y);
    if (tool === "arrow" ? w + h > 4 : w > 2 && h > 2) {
      commit({ ...state, marks: [...state.marks, { tool, from: start, to: end }] });
    }
  };
  box.onlostpointercapture = () => {
    box.onpointermove = box.onpointerup = null;
    renderWorkbench();
  };
};

function savePng() {
  // Draw clean canvas without review highlights before cropping
  const clean = document.createElement("canvas");
  clean.width = W;
  clean.height = H;
  drawSpecimen(clean, state, t.canvas);

  const out = document.createElement("canvas");
  cropCanvas(clean, out, state);
  out.toBlob((blob) => {
    if (!blob) return;
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = "QuanPaste-Capture.png";
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 30000);
  });
}

function focusWorkbench(toolIdx = 0) {
  $(".desk").scrollIntoView({ block: "center" });
  selectTool(toolIdx);
  if (toolIdx === 0) {
    $(".se").focus({ preventScroll: true });
  } else {
    box.focus({ preventScroll: true });
  }
  const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
  if (!reduced) {
    box.animate([{ opacity: 0.35 }, { opacity: 1 }], { duration: 320 });
  }
}

$("#try").onclick = () => focusWorkbench(0);
$("#mb-capture").onclick = () => focusWorkbench(0);

// ============================================================
// 2. FLOATING DESKTOP PIN MANAGER (Multi-pin + Scroll Resize + ⌥Opacity)
// ============================================================
const pinLayer = $("#pin-layer");
const pinCountEl = $("#pin-count");
const mbPinsBtn = $<HTMLButtonElement>("#mb-pins");

let pinsHidden = false;
let pinZ = 50;
let pinSeq = 0;

function updatePinCounter() {
  const count = pinLayer.children.length;
  pinCountEl.textContent = String(count);
  mbPinsBtn.classList.toggle("active", count > 0 && !pinsHidden);
  mbPinsBtn.classList.toggle("muted", count > 0 && pinsHidden);
}

function toggleAllPins() {
  if (pinLayer.children.length === 0) return;
  pinsHidden = !pinsHidden;
  pinLayer.hidden = pinsHidden;
  updatePinCounter();
}

mbPinsBtn.onclick = toggleAllPins;

interface SwatchData {
  hex: string;
  rgb: string;
  hsl: string;
  name: string;
}

function spawnPin(
  kind: "canvas" | "code" | "swatch",
  payload?: SwatchData,
) {
  // Unhide pins if user creates a new one
  if (pinsHidden) {
    pinsHidden = false;
    pinLayer.hidden = false;
  }

  // Keep max 4 pins on screen so viewport stays tidy
  if (pinLayer.children.length >= 4) {
    pinLayer.firstElementChild?.remove();
  }

  const card = document.createElement("aside");
  card.className = `pin-win pin-${kind}`;
  card.style.zIndex = String(++pinZ);

  let scale = 1;
  let opacity = 1;

  const bar = document.createElement("div");
  bar.className = "pin-bar";

  const moveBtn = document.createElement("button");
  moveBtn.type = "button";
  moveBtn.className = "pin-move";
  moveBtn.setAttribute("aria-label", t.pinControls.move);
  moveBtn.innerHTML = `<span class="pin-dots"><i></i><i></i><i></i></span><code class="pin-stat">100%</code>`;

  const statEl = moveBtn.querySelector<HTMLElement>(".pin-stat")!;

  const minBtn = document.createElement("button");
  minBtn.type = "button";
  minBtn.className = "pin-min";
  minBtn.setAttribute("aria-label", t.pinControls.collapse);
  minBtn.textContent = "−";

  const closeBtn = document.createElement("button");
  closeBtn.type = "button";
  closeBtn.className = "pin-close";
  closeBtn.setAttribute("aria-label", t.pinControls.close);
  closeBtn.textContent = "×";

  bar.append(moveBtn, minBtn, closeBtn);

  const body = document.createElement("div");
  body.className = "pin-body";

  if (kind === "canvas") {
    const clean = document.createElement("canvas");
    clean.width = W;
    clean.height = H;
    drawSpecimen(clean, state, t.canvas);
    const snap = document.createElement("canvas");
    cropCanvas(clean, snap, state);
    body.append(snap);
  } else if (kind === "code") {
    const pre = document.createElement("pre");
    pre.replaceChildren(
      ...Array.from($("#code-snippet").childNodes, (n) => n.cloneNode(true)),
    );
    body.append(pre);
  } else if (kind === "swatch" && payload) {
    const formats = [payload.hex, payload.rgb, payload.hsl];
    let fIdx = 0;
    const sw = document.createElement("button");
    sw.type = "button";
    sw.className = "pin-swatch-face";
    sw.style.background = payload.hex;
    sw.innerHTML = `<strong>${payload.hex}</strong><span>${payload.name} · ${payload.rgb}</span>`;
    sw.onclick = (e) => {
      e.stopPropagation();
      fIdx = (fIdx + 1) % formats.length;
      sw.querySelector("strong")!.textContent = formats[fIdx];
      try {
        navigator.clipboard?.writeText(formats[fIdx]);
      } catch {}
    };
    body.append(sw);
  }

  const tip = document.createElement("div");
  tip.className = "pin-tip";
  tip.textContent = t.pinControls.tip;

  card.append(bar, body, tip);
  pinLayer.append(card);

  const offset = (pinSeq++ % 3) * 26;
  const place = (left: number, top: number) => {
    const maxL = Math.max(8, innerWidth - card.offsetWidth - 8);
    const maxT = Math.max(46, innerHeight - card.offsetHeight - 8);
    card.style.left = clamp(left, maxL, 8) + "px";
    card.style.top = clamp(top, maxT, 46) + "px";
  };

  place(
    innerWidth - card.offsetWidth - 24 - offset,
    innerHeight - card.offsetHeight - 24 - offset,
  );

  const bringFront = () => {
    card.style.zIndex = String(++pinZ);
  };
  card.addEventListener("pointerdown", bringFront);

  const applyTransform = () => {
    const pct = Math.round(scale * 100);
    const opPct = Math.round(opacity * 100);
    card.style.opacity = String(opacity);
    card.style.transform = `scale(${scale})`;
    card.style.transformOrigin = "top left";
    statEl.textContent = opPct < 100 ? `${pct}% · α${opPct}%` : `${pct}%`;
  };

  // Scroll to resize; Alt/Option + scroll for opacity!
  card.addEventListener(
    "wheel",
    (e) => {
      e.preventDefault();
      const dir = e.deltaY < 0 ? 1 : -1;
      if (e.altKey) {
        opacity = clamp(Math.round((opacity + dir * 0.08) * 100) / 100, 1, 0.3);
      } else {
        scale = clamp(Math.round((scale + dir * 0.06) * 100) / 100, 1.35, 0.65);
      }
      applyTransform();
    },
    { passive: false },
  );

  card.addEventListener("dblclick", () => {
    scale = 1;
    opacity = 1;
    applyTransform();
  });

  let startX = 0,
    startY = 0;
  for (const dragEl of [moveBtn, body]) {
    bindDrag(
      dragEl,
      () => {
        bringFront();
        startX = card.offsetLeft;
        startY = card.offsetTop;
      },
      (dx, dy) => place(startX + dx, startY + dy),
    );
  }

  bindArrowKeys(moveBtn, (dx, dy) =>
    place(card.offsetLeft + dx, card.offsetTop + dy),
  );

  minBtn.onclick = () => {
    card.classList.toggle("collapsed");
    place(card.offsetLeft, card.offsetTop);
  };

  closeBtn.onclick = () => {
    card.remove();
    updatePinCounter();
  };

  updatePinCounter();
}

window.addEventListener("resize", () => {
  for (const el of Array.from(pinLayer.children) as HTMLElement[]) {
    el.style.left =
      clamp(el.offsetLeft, Math.max(8, innerWidth - el.offsetWidth - 8), 8) +
      "px";
    el.style.top =
      clamp(el.offsetTop, Math.max(46, innerHeight - el.offsetHeight - 8), 46) +
      "px";
  }
});

// Wire workbench toolbar buttons
const toolActions = [
  () => selectTool(0),
  () => selectTool(1),
  () => selectTool(2),
  () => selectTool(3),
  () => selectTool(4),
  triggerAutoDetect,
  () => {
    const prev = undoStack.pop();
    if (prev) {
      state = prev;
      renderWorkbench();
      hintEl.textContent = t.hints[mode] || t.hints[0];
    }
  },
  () => spawnPin("canvas"),
  savePng,
  () => {
    reviewBoxes = [];
    reviewIndex = 0;
    undoStack.length = 0;
    state = { ...original, marks: [] };
    selectTool(0);
    renderWorkbench();
  },
];

tools.forEach((btn, idx) => {
  btn.onclick = toolActions[idx];
});

// Initial render
selectTool(0);
$(".desk").classList.add("ready");

// ============================================================
// 3. MENU BAR EYEDROPPER POPOVER (⌥C)
// ============================================================
const colorBtn = $<HTMLButtonElement>("#mb-color");
const colorPop = $("#color-popover");
const colorClose = $<HTMLButtonElement>("#color-close");
const colorPreview = $("#color-preview");
const colorValue = $("#color-value");
const colorCopyBtn = $<HTMLButtonElement>("#color-copy");
const colorPinBtn = $<HTMLButtonElement>("#color-pin");
const swatchBtns = all<HTMLButtonElement>(".swatch-dot");
const fmtBtns = all<HTMLButtonElement>("[data-fmt]");

let activeSwatch: SwatchData = {
  hex: swatchBtns[0].dataset.hex!,
  rgb: swatchBtns[0].dataset.rgb!,
  hsl: swatchBtns[0].dataset.hsl!,
  name: swatchBtns[0].dataset.name!,
};
let activeFmt: "hex" | "rgb" | "hsl" = "hex";

function updateColorPopover() {
  colorPreview.style.background = activeSwatch.hex;
  colorValue.textContent = activeSwatch[activeFmt];
  fmtBtns.forEach((b) =>
    b.setAttribute("aria-pressed", String(b.dataset.fmt === activeFmt)),
  );
  swatchBtns.forEach((b) =>
    b.setAttribute("aria-pressed", String(b.dataset.hex === activeSwatch.hex)),
  );
}

function toggleColorPopover(force?: boolean) {
  const next = force ?? colorPop.hidden;
  colorPop.hidden = !next;
  colorBtn.setAttribute("aria-expanded", String(next));
}

colorBtn.onclick = () => toggleColorPopover();
colorClose.onclick = () => toggleColorPopover(false);

swatchBtns.forEach((btn) => {
  btn.onclick = () => {
    activeSwatch = {
      hex: btn.dataset.hex!,
      rgb: btn.dataset.rgb!,
      hsl: btn.dataset.hsl!,
      name: btn.dataset.name!,
    };
    updateColorPopover();
  };
});

fmtBtns.forEach((btn) => {
  btn.onclick = () => {
    activeFmt = btn.dataset.fmt as "hex" | "rgb" | "hsl";
    updateColorPopover();
  };
});

colorCopyBtn.onclick = () => {
  const val = activeSwatch[activeFmt];
  try {
    navigator.clipboard?.writeText(val);
  } catch {}
  const span = colorCopyBtn.querySelector("span")!;
  span.textContent = t.eyedropper.copied;
  setTimeout(() => (span.textContent = t.eyedropper.copy), 1400);
};

colorPinBtn.onclick = () => {
  spawnPin("swatch", activeSwatch);
  toggleColorPopover(false);
};

// ============================================================
// 4. PLATE 01: VERTICAL SCROLL-STITCH SIMULATOR
// ============================================================
const scrollAutoBtn = $<HTMLButtonElement>("#scroll-auto");
const scrollUndoBtn = $<HTMLButtonElement>("#scroll-undo");
const scrollResetBtn = $<HTMLButtonElement>("#scroll-reset");
const scrollStatusEl = $("#scroll-status");
const scrollViewport = $("#scroll-viewport");
const tailStrip = $("#tail-strip");
const stitchPxEl = $("#stitch-px");

const logEntries = all<HTMLElement>(".log-entry");
let autoTimer: number | null = null;
let programmaticScroll = false;
let stitchedCount = 2; // Initial visible entries in viewport
const stitchHistory: number[] = [];

function renderTail() {
  const clamped = clamp(stitchedCount, logEntries.length, 1);
  tailStrip.replaceChildren();
  for (let i = 0; i < clamped; i++) {
    const src = logEntries[i];
    const ver = src.querySelector("b")?.textContent || "";
    const tag = src.querySelector("span")?.textContent || "";
    const slice = document.createElement("div");
    slice.className = "tail-slice" + (i === clamped - 1 ? " latest" : "");
    slice.innerHTML = `<code>${ver}</code><span>${tag}</span>`;
    tailStrip.append(slice);
  }
  tailStrip.scrollTop = tailStrip.scrollHeight;
  stitchPxEl.textContent = `${clamped * 280} px`;
  scrollUndoBtn.disabled = stitchHistory.length === 0;
}

function stopAutoScroll(statusText?: string) {
  if (autoTimer !== null) {
    clearInterval(autoTimer);
    autoTimer = null;
  }
  scrollAutoBtn.querySelector("span")!.textContent = t.scrollLab.autoBtn;
  scrollAutoBtn.classList.remove("running");
  if (statusText) scrollStatusEl.textContent = statusText;
}

function stepScroll() {
  const maxScroll = Math.max(
    1,
    scrollViewport.scrollHeight - scrollViewport.clientHeight,
  );
  if (stitchedCount >= logEntries.length) {
    stopAutoScroll(t.scrollLab.modeDone);
    return;
  }
  stitchHistory.push(stitchedCount);
  stitchedCount = Math.min(logEntries.length, stitchedCount + 1);
  const ratio = (stitchedCount - 2) / Math.max(1, logEntries.length - 2);
  programmaticScroll = true;
  scrollViewport.scrollTo({
    top: Math.round(ratio * maxScroll),
    behavior: matchMedia("(prefers-reduced-motion: reduce)").matches
      ? "auto"
      : "smooth",
  });
  setTimeout(() => (programmaticScroll = false), 260);
  renderTail();
  if (stitchedCount >= logEntries.length) {
    stopAutoScroll(t.scrollLab.modeDone);
  }
}

scrollAutoBtn.onclick = () => {
  if (autoTimer !== null) {
    stopAutoScroll(t.scrollLab.modeIdle);
    return;
  }
  if (stitchedCount >= logEntries.length) {
    stitchedCount = 2;
    stitchHistory.length = 0;
    programmaticScroll = true;
    scrollViewport.scrollTop = 0;
    setTimeout(() => (programmaticScroll = false), 120);
    renderTail();
  }
  scrollAutoBtn.querySelector("span")!.textContent = t.scrollLab.pauseBtn;
  scrollAutoBtn.classList.add("running");
  scrollStatusEl.textContent = t.scrollLab.modeAuto;
  stepScroll();
  autoTimer = window.setInterval(stepScroll, 850);
};

// Manual scroll takeover!
scrollViewport.addEventListener(
  "scroll",
  () => {
    if (programmaticScroll) return;
    if (autoTimer !== null) {
      stopAutoScroll(t.scrollLab.modeManual);
    } else {
      scrollStatusEl.textContent = t.scrollLab.modeManual;
    }
    const maxScroll = Math.max(
      1,
      scrollViewport.scrollHeight - scrollViewport.clientHeight,
    );
    const ratio = clamp(scrollViewport.scrollTop / maxScroll, 1, 0);
    const computed = Math.max(
      2,
      Math.min(
        logEntries.length,
        2 + Math.round(ratio * (logEntries.length - 2)),
      ),
    );
    if (computed !== stitchedCount) {
      stitchHistory.push(stitchedCount);
      stitchedCount = computed;
      renderTail();
    }
  },
  { passive: true },
);

scrollUndoBtn.onclick = () => {
  stopAutoScroll(t.scrollLab.modeIdle);
  const prev = stitchHistory.pop();
  if (prev === undefined) return;
  stitchedCount = prev;
  const maxScroll = Math.max(
    0,
    scrollViewport.scrollHeight - scrollViewport.clientHeight,
  );
  const ratio = Math.max(0, stitchedCount - 2) / Math.max(1, logEntries.length - 2);
  programmaticScroll = true;
  scrollViewport.scrollTop = Math.round(ratio * maxScroll);
  setTimeout(() => (programmaticScroll = false), 120);
  renderTail();
};

scrollResetBtn.onclick = () => {
  stopAutoScroll(t.scrollLab.modeIdle);
  stitchedCount = 2;
  stitchHistory.length = 0;
  programmaticScroll = true;
  scrollViewport.scrollTop = 0;
  setTimeout(() => (programmaticScroll = false), 120);
  renderTail();
};

renderTail();

// ============================================================
// 5. PLATE 02: OFFLINE REDACTION COMPARE & CATEGORY TOGGLES
// ============================================================
const cmpAfter = $<HTMLCanvasElement>("#cmp-after");
const cmpBefore = $<HTMLCanvasElement>("#cmp-before");
const cmpSlider = $<HTMLInputElement>("#cmp-slider");
const cmpWrap = $(".compare");
const catPills = all<HTMLButtonElement>(".cat-pill");
const enabledCats = new Set<number>([0, 1, 2, 3]);

function renderRedactionLab() {
  drawRedactionCompare(cmpBefore, t.canvas, enabledCats, false);
  drawRedactionCompare(cmpAfter, t.canvas, enabledCats, true);
}

cmpSlider.oninput = () => {
  cmpWrap.style.setProperty("--pos", cmpSlider.value + "%");
};

catPills.forEach((pill) => {
  pill.onclick = () => {
    const idx = Number(pill.dataset.cat);
    if (enabledCats.has(idx)) {
      if (enabledCats.size === 1) return; // Keep at least one active
      enabledCats.delete(idx);
    } else {
      enabledCats.add(idx);
    }
    pill.setAttribute("aria-pressed", String(enabledCats.has(idx)));
    renderRedactionLab();
  };
});

renderRedactionLab();

// ============================================================
// 6. PLATE 03: PINS & SWATCH DECK
// ============================================================
$("#pin-code-btn").onclick = () => spawnPin("code");

for (const swBtn of all<HTMLButtonElement>(".deck-swatch")) {
  swBtn.onclick = () => {
    spawnPin("swatch", {
      hex: swBtn.dataset.pinSwatch!,
      rgb: swBtn.dataset.rgb!,
      hsl: swBtn.dataset.hsl!,
      name: swBtn.dataset.name!,
    });
  };
}

// ============================================================
// 7. PLATE 04: LOCAL SQLITE FTS5 HISTORY SEARCH
// ============================================================
const histInput = $<HTMLInputElement>("#history-input");
const histRows = all<HTMLButtonElement>(".hist-row");
const histEmpty = $("#hist-empty");

function escapeRegExp(s: string) {
  return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function highlightText(el: HTMLElement, raw: string, query: string) {
  el.textContent = "";
  if (!query) {
    el.textContent = raw;
    return;
  }
  const re = new RegExp(`(${escapeRegExp(query)})`, "gi");
  const parts = raw.split(re);
  for (const part of parts) {
    if (part.toLowerCase() === query.toLowerCase()) {
      const m = document.createElement("mark");
      m.textContent = part;
      el.append(m);
    } else {
      el.append(document.createTextNode(part));
    }
  }
}

histInput.oninput = () => {
  const q = histInput.value.trim();
  const qLower = q.toLowerCase();
  let visible = 0;
  for (const row of histRows) {
    const hay =
      (row.dataset.ocr || "").toLowerCase() +
      " " +
      (row.querySelector(".hist-title")?.textContent || "").toLowerCase();
    const match = !qLower || hay.includes(qLower);
    row.hidden = !match;
    if (match) {
      visible++;
      const prevEl = row.querySelector<HTMLElement>(".hist-preview")!;
      highlightText(prevEl, row.dataset.preview || "", q);
    }
  }
  histEmpty.hidden = visible > 0;
};

histRows.forEach((row) => {
  row.onclick = () => {
    const act = row.dataset.action;
    if (act === "editor") {
      focusWorkbench(1);
    } else if (act === "pin") {
      spawnPin("code");
    } else if (act === "color") {
      toggleColorPopover(true);
    } else if (act === "cli") {
      $("#reference").scrollIntoView({ behavior: "smooth" });
    }
  };
});

$("#reopen-workbench").onclick = () => focusWorkbench(1);

// ============================================================
// 8. LIGHTBOX DIALOG FOR REAL MACOS SCREENSHOTS / GIFS
// ============================================================
const dialog = $<HTMLDialogElement>("#lightbox");
const lbImg = $<HTMLImageElement>("#lb-img");
const lbCaption = $("#lb-caption");

for (const el of all<HTMLElement>("[data-shot]")) {
  el.onclick = () => {
    lbImg.src = el.dataset.shot!;
    lbImg.alt = el.dataset.title || "QuanPaste";
    lbCaption.textContent = el.dataset.title || "";
    dialog.showModal();
  };
}

dialog.onclick = (e) => {
  if (e.target === dialog) dialog.close();
};
dialog.onclose = () => {
  lbImg.removeAttribute("src");
};

// ============================================================
// 9. REFERENCE TABS & CLI COPY
// ============================================================
const tabGlobal = $<HTMLButtonElement>("#tab-global");
const tabEditor = $<HTMLButtonElement>("#tab-editor");
const panelGlobal = $("#panel-global");
const panelEditor = $("#panel-editor");

function switchRefTab(which: "global" | "editor") {
  const isGlobal = which === "global";
  tabGlobal.setAttribute("aria-selected", String(isGlobal));
  tabEditor.setAttribute("aria-selected", String(!isGlobal));
  panelGlobal.hidden = !isGlobal;
  panelEditor.hidden = isGlobal;
}

tabGlobal.onclick = () => switchRefTab("global");
tabEditor.onclick = () => switchRefTab("editor");

const copyCliBtn = $<HTMLButtonElement>("#copy-cli");
copyCliBtn.onclick = () => {
  const code = $("#cli-code").textContent || "";
  try {
    navigator.clipboard?.writeText(code);
  } catch {}
  const span = copyCliBtn.querySelector("span")!;
  const orig = span.textContent;
  span.textContent = copyCliBtn.dataset.copied || "Copied";
  setTimeout(() => {
    span.textContent = orig;
  }, 1500);
};

// ============================================================
// 10. GLOBAL KEYBOARD SHORTCUTS (Authentic QuanPaste muscle memory)
// ============================================================
document.addEventListener("keydown", (e) => {
  const target = e.target as HTMLElement | null;
  const inInput =
    target &&
    (target.tagName === "INPUT" ||
      target.tagName === "TEXTAREA" ||
      target.isContentEditable);

  if (e.key === "Escape") {
    if (!colorPop.hidden) toggleColorPopover(false);
    if (reviewBoxes.length > 0) {
      reviewBoxes = [];
      selectTool(0);
    }
    return;
  }

  if (inInput) return;

  // Option + A/C/H (using e.code because macOS Option changes e.key)
  if (e.altKey && !e.metaKey && !e.ctrlKey) {
    if (e.code === "KeyA") {
      e.preventDefault();
      focusWorkbench(0);
    } else if (e.code === "KeyC") {
      e.preventDefault();
      toggleColorPopover();
    } else if (e.code === "KeyH") {
      e.preventDefault();
      toggleAllPins();
    }
    return;
  }

  // Single-key tool shortcuts only when focus is inside the workbench
  if (!e.metaKey && !e.ctrlKey && !e.altKey && $(".desk").contains(target)) {
    const k = e.key.toLowerCase();
    if (k === "v") selectTool(0);
    else if (k === "r") selectTool(1);
    else if (k === "a") selectTool(2);
    else if (k === "n") selectTool(3);
    else if (k === "x") selectTool(4);
    else if (k === "y") triggerAutoDetect();
    else if (k === "p") spawnPin("canvas");
  }
});

// Close color popover on outside click
document.addEventListener("click", (e) => {
  const target = e.target as Node;
  if (!colorPop.hidden && !colorPop.contains(target) && !colorBtn.contains(target)) {
    toggleColorPopover(false);
  }
});
