export const W = 1200;
export const H = 760;

export type Point = { x: number; y: number };
export type MarkTool = "rect" | "arrow" | "badge" | "mask";

export type Mark = {
  tool: MarkTool;
  from: Point;
  to: Point;
  number?: number;
};

export type Region = {
  id: string;
  x: number;
  y: number;
  r: number;
  b: number;
};

export type SensitiveBox = {
  id: string;
  categoryIndex: number; // 0 email, 1 phone, 2 token, 3 ip
  label: string;
  x: number;
  y: number;
  r: number;
  b: number;
};

export const SNAP_REGIONS: Region[] = [
  { id: "full", x: 0, y: 0, r: W, b: H },
  { id: "window", x: 56, y: 42, r: 1144, b: 718 },
  { id: "creds", x: 96, y: 146, r: 620, b: 604 },
  { id: "checks", x: 648, y: 146, r: 1104, b: 604 },
];

// Coordinates matching the drawn credential values inside the macOS specimen window
export const SENSITIVE_BOXES: SensitiveBox[] = [
  { id: "email", categoryIndex: 0, label: "EMAIL", x: 230, y: 298, r: 576, b: 342 },
  { id: "phone", categoryIndex: 1, label: "PHONE", x: 230, y: 368, r: 516, b: 412 },
  { id: "token", categoryIndex: 2, label: "TOKEN", x: 230, y: 438, r: 586, b: 482 },
  { id: "ip", categoryIndex: 3, label: "IPv4", x: 230, y: 508, r: 446, b: 552 },
];

export type Edit = {
  x: number;
  y: number;
  r: number;
  b: number;
  marks: Mark[];
};

export const original: Edit = {
  x: 56,
  y: 42,
  r: 1144,
  b: 718,
  marks: [],
};

export interface CanvasStrings {
  winTitle: string;
  cardA: string;
  ownerLabel: string;
  emailLabel: string;
  phoneLabel: string;
  tokenLabel: string;
  hostLabel: string;
  cardB: string;
  check1: string;
  check2: string;
  check3: string;
  swatchTitle: string;
  status: string;
}

export function clamp(n: number, max: number, min = 0) {
  return Math.max(min, Math.min(n, max));
}

export function resize(start: Edit, dir: string, dx: number, dy: number): Edit {
  const a = { ...start };
  if (dir.includes("w")) a.x = clamp(a.x + dx, a.r - 180, 0);
  if (dir.includes("e")) a.r = clamp(a.r + dx, W, a.x + 180);
  if (dir.includes("n")) a.y = clamp(a.y + dy, a.b - 120, 0);
  if (dir.includes("s")) a.b = clamp(a.b + dy, H, a.y + 120);
  return a;
}

function roundRect(
  c: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  r: number,
) {
  c.beginPath();
  c.roundRect(x, y, w, h, r);
}

export function drawSpecimen(
  canvas: HTMLCanvasElement,
  edit: Edit,
  strings: CanvasStrings,
  review?: { boxes: SensitiveBox[]; activeIndex: number },
) {
  const c = canvas.getContext("2d")!;
  c.clearRect(0, 0, W, H);

  // Subtle warm architectural drafting backdrop outside the macOS window
  const bg = c.createLinearGradient(0, 0, W, H);
  bg.addColorStop(0, "#DFE5EE");
  bg.addColorStop(0.55, "#E8E6DF");
  bg.addColorStop(1, "#D8DFEA");
  c.fillStyle = bg;
  c.fillRect(0, 0, W, H);

  // Subtle architectural registration lines on the desktop backdrop
  c.strokeStyle = "rgba(20, 29, 46, 0.06)";
  c.lineWidth = 1;
  for (let gx = 56; gx < W; gx += 136) {
    c.beginPath();
    c.moveTo(gx, 0);
    c.lineTo(gx, H);
    c.stroke();
  }
  for (let gy = 42; gy < H; gy += 135) {
    c.beginPath();
    c.moveTo(0, gy);
    c.lineTo(W, gy);
    c.stroke();
  }

  // Native macOS Window (56, 42 -> 1144, 718 => 1088 x 676) with 18px rounded corners
  const wx = 56,
    wy = 42,
    ww = 1088,
    wh = 676;
  c.save();
  c.shadowColor = "rgba(15, 23, 42, 0.22)";
  c.shadowBlur = 42;
  c.shadowOffsetY = 18;
  roundRect(c, wx, wy, ww, wh, 18);
  c.fillStyle = "#FCFBF8";
  c.fill();
  c.restore();

  // Clip everything inside window rounded corners
  c.save();
  roundRect(c, wx, wy, ww, wh, 18);
  c.clip();

  // macOS Titlebar
  c.fillStyle = "#F2F0EB";
  c.fillRect(wx, wy, ww, 58);
  c.fillStyle = "#DFDCD4";
  c.fillRect(wx, wy + 57, ww, 1);

  // Traffic lights
  const lights = ["#FF5F56", "#FFBD2E", "#27C93F"];
  lights.forEach((col, idx) => {
    c.beginPath();
    c.arc(wx + 28 + idx * 24, wy + 29, 7, 0, Math.PI * 2);
    c.fillStyle = col;
    c.fill();
  });

  // Titlebar text
  c.fillStyle = "#485060";
  c.font = '600 17px -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif';
  c.textAlign = "center";
  c.textBaseline = "middle";
  c.fillText(strings.winTitle, wx + ww / 2, wy + 29);

  // Version pill on top-right of titlebar
  roundRect(c, wx + ww - 134, wy + 15, 108, 28, 14);
  c.fillStyle = "#E6E8EF";
  c.fill();
  c.fillStyle = "#2354F5";
  c.font = '600 13px ui-monospace, Menlo, monospace';
  c.fillText("arm64 · 1.0", wx + ww - 80, wy + 29);

  c.textAlign = "left";

  // Left Subview Card: Credentials & Contact Info (96, 146 -> 620, 604)
  const cx = 96,
    cy = 146,
    cw = 524,
    ch = 458;
  roundRect(c, cx, cy, cw, ch, 14);
  c.fillStyle = "#FFFFFF";
  c.fill();
  c.strokeStyle = "#DEDAD1";
  c.lineWidth = 1.5;
  c.stroke();

  // Card A Header
  c.fillStyle = "#2354F5";
  c.font = '700 13px ui-monospace, Menlo, "PingFang SC", monospace';
  c.fillText("01  " + strings.cardA, cx + 26, cy + 36);
  c.fillStyle = "#ECEAE3";
  c.fillRect(cx + 26, cy + 56, cw - 52, 1);

  // Credential rows
  const rows = [
    { label: strings.ownerLabel, value: "Lin Wei (Release Maintainer)", sensitive: false, y: 248 },
    { label: strings.emailLabel, value: "ops@studio-north.example", sensitive: true, y: 318 },
    { label: strings.phoneLabel, value: "+1 (415) 555-0192", sensitive: true, y: 388 },
    { label: strings.tokenLabel, value: "qp_live_9482a7c1f0e38b", sensitive: true, y: 458 },
    { label: strings.hostLabel, value: "192.168.14.28", sensitive: true, y: 528 },
  ];

  rows.forEach((row) => {
    c.fillStyle = "#6B7280";
    c.font = '600 14px ui-monospace, Menlo, "PingFang SC", monospace';
    c.fillText(row.label, cx + 26, row.y);

    if (row.sensitive) {
      roundRect(c, cx + 132, row.y - 20, cw - 156, 40, 8);
      c.fillStyle = "#F6F4EE";
      c.fill();
    }

    c.fillStyle = "#141820";
    c.font = row.sensitive
      ? '500 20px ui-monospace, Menlo, monospace'
      : '600 19px -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif';
    c.fillText(row.value, cx + 144, row.y);
  });

  // Right Subview Card: Checklist + Color Swatches (648, 146 -> 1104, 604)
  const rx = 648,
    ry = 146,
    rw = 456,
    rh = 458;
  roundRect(c, rx, ry, rw, rh, 14);
  c.fillStyle = "#FFFFFF";
  c.fill();
  c.strokeStyle = "#DEDAD1";
  c.lineWidth = 1.5;
  c.stroke();

  c.fillStyle = "#E04622";
  c.font = '700 13px ui-monospace, Menlo, "PingFang SC", monospace';
  c.fillText("02  " + strings.cardB, rx + 26, ry + 36);
  c.fillStyle = "#ECEAE3";
  c.fillRect(rx + 26, ry + 56, rw - 52, 1);

  const checks = [
    { done: true, text: strings.check1, y: 242 },
    { done: true, text: strings.check2, y: 300 },
    { done: false, text: strings.check3, y: 358 },
  ];

  checks.forEach((item) => {
    roundRect(c, rx + 26, item.y - 12, 24, 24, 6);
    if (item.done) {
      c.fillStyle = "#2354F5";
      c.fill();
      c.strokeStyle = "#FFFFFF";
      c.lineWidth = 2.6;
      c.lineCap = "round";
      c.lineJoin = "round";
      c.beginPath();
      c.moveTo(rx + 32, item.y);
      c.lineTo(rx + 36, item.y + 4);
      c.lineTo(rx + 44, item.y - 5);
      c.stroke();
    } else {
      c.strokeStyle = "#E04622";
      c.lineWidth = 2;
      c.stroke();
    }
    c.fillStyle = item.done ? "#262C38" : "#11151E";
    c.font = (item.done ? "500" : "600") + ' 17px -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif';
    c.fillText(item.text, rx + 64, item.y);
  });

  // Swatches inside Right Card
  c.fillStyle = "#6B7280";
  c.font = '700 13px ui-monospace, Menlo, "PingFang SC", monospace';
  c.fillText(strings.swatchTitle, rx + 26, 434);

  const swatches = [
    { hex: "#2354F5", name: "COBALT", x: rx + 26 },
    { hex: "#E04622", name: "INK", x: rx + 166 },
    { hex: "#0F766E", name: "PINE", x: rx + 306 },
  ];
  swatches.forEach((sw) => {
    roundRect(c, sw.x, 456, 124, 112, 10);
    c.fillStyle = sw.hex;
    c.fill();
    c.fillStyle = "#FFFFFF";
    c.font = '700 15px ui-monospace, Menlo, monospace';
    c.fillText(sw.hex, sw.x + 14, 526);
    c.fillStyle = "rgba(255,255,255,0.78)";
    c.font = '600 11px ui-monospace, Menlo, monospace';
    c.fillText(sw.name, sw.x + 14, 548);
  });

  // Bottom Status Strip inside Window
  c.fillStyle = "#F4F2EC";
  c.fillRect(wx, wy + wh - 58, ww, 58);
  c.fillStyle = "#DFDCD4";
  c.fillRect(wx, wy + wh - 58, ww, 1);
  c.fillStyle = "#5B6374";
  c.font = '500 14px ui-monospace, Menlo, "PingFang SC", monospace';
  c.fillText(strings.status, wx + 40, wy + wh - 29);

  c.restore();

  // Window hairline border
  roundRect(c, wx, wy, ww, wh, 18);
  c.strokeStyle = "rgba(17, 24, 39, 0.14)";
  c.lineWidth = 1.5;
  c.stroke();

  // Clipped user marks (strictly inside selection box!)
  c.save();
  c.beginPath();
  c.rect(edit.x, edit.y, edit.r - edit.x, edit.b - edit.y);
  c.clip();

  for (const mark of edit.marks) {
    paintMark(c, mark);
  }

  // Optional auto-detect review overlay boxes (never baked into saved PNG unless redacted as mask)
  if (review && review.boxes.length > 0) {
    review.boxes.forEach((box, idx) => {
      const active = idx === review.activeIndex;
      c.save();
      c.fillStyle = active ? "rgba(224, 70, 34, 0.22)" : "rgba(245, 158, 11, 0.16)";
      c.fillRect(box.x, box.y, box.r - box.x, box.b - box.y);
      c.strokeStyle = active ? "#E04622" : "#D97706";
      c.lineWidth = active ? 3 : 2;
      c.setLineDash(active ? [] : [6, 5]);
      c.strokeRect(box.x, box.y, box.r - box.x, box.b - box.y);
      c.setLineDash([]);

      // Tiny pill label
      c.fillStyle = active ? "#E04622" : "#B45309";
      const tagW = 68;
      c.fillRect(box.x, box.y - 20, tagW, 20);
      c.fillStyle = "#FFFFFF";
      c.font = '700 11px ui-monospace, Menlo, monospace';
      c.textAlign = "left";
      c.textBaseline = "middle";
      c.fillText(box.label, box.x + 7, box.y - 10);
      c.restore();
    });
  }

  c.restore();
}

function paintMark(c: CanvasRenderingContext2D, mark: Mark) {
  const { tool, from, to } = mark;
  const dx = to.x - from.x;
  const dy = to.y - from.y;

  if (tool === "mask") {
    c.fillStyle = "#000000";
    c.fillRect(from.x, from.y, dx, dy);
    return;
  }

  if (tool === "badge") {
    const r = 22;
    c.save();
    c.shadowColor = "rgba(0,0,0,0.28)";
    c.shadowBlur = 10;
    c.shadowOffsetY = 3;
    c.beginPath();
    c.arc(from.x, from.y, r, 0, Math.PI * 2);
    c.fillStyle = "#E04622";
    c.fill();
    c.restore();

    c.lineWidth = 3;
    c.strokeStyle = "#FFFFFF";
    c.beginPath();
    c.arc(from.x, from.y, r, 0, Math.PI * 2);
    c.stroke();

    c.fillStyle = "#FFFFFF";
    c.font = '800 22px -apple-system, BlinkMacSystemFont, sans-serif';
    c.textAlign = "center";
    c.textBaseline = "middle";
    c.fillText(String(mark.number ?? 1), from.x, from.y + 1);
    return;
  }

  c.save();
  c.strokeStyle = "#E04622";
  c.lineCap = "round";
  c.lineJoin = "round";
  c.lineWidth = 6;

  if (tool === "rect") {
    const x = Math.min(from.x, to.x);
    const y = Math.min(from.y, to.y);
    const w = Math.abs(dx);
    const h = Math.abs(dy);
    roundRect(c, x, y, w, h, 10);
    c.stroke();
  } else if (tool === "arrow") {
    const angle = Math.atan2(dy, dx);
    const headLen = Math.min(34, Math.hypot(dx, dy) * 0.42);
    c.beginPath();
    c.moveTo(from.x, from.y);
    c.lineTo(to.x, to.y);
    for (const spread of [angle - 0.48, angle + 0.48]) {
      c.moveTo(to.x, to.y);
      c.lineTo(to.x - headLen * Math.cos(spread), to.y - headLen * Math.sin(spread));
    }
    c.stroke();
  }
  c.restore();
}

export function drawRedactionCompare(
  canvas: HTMLCanvasElement,
  strings: CanvasStrings,
  enabledCategories: Set<number>,
  applyMasks: boolean,
) {
  const marks: Mark[] = applyMasks
    ? SENSITIVE_BOXES.filter((b) => enabledCategories.has(b.categoryIndex)).map((b) => ({
        tool: "mask" as const,
        from: { x: b.x, y: b.y },
        to: { x: b.r, y: b.b },
      }))
    : [];

  // Render full specimen to offscreen then crop tightly onto the Credentials Card (96, 146 -> 620, 604)
  const off = document.createElement("canvas");
  off.width = W;
  off.height = H;
  drawSpecimen(off, { x: 0, y: 0, r: W, b: H, marks }, strings);

  const sx = 96,
    sy = 146,
    sw = 524,
    sh = 458;
  canvas.width = sw;
  canvas.height = sh;
  canvas.getContext("2d")!.drawImage(off, sx, sy, sw, sh, 0, 0, sw, sh);
}

export function cropCanvas(
  source: HTMLCanvasElement,
  out: HTMLCanvasElement,
  edit: Edit,
) {
  const w = edit.r - edit.x;
  const h = edit.b - edit.y;
  out.width = w;
  out.height = h;
  out.getContext("2d")!.drawImage(source, edit.x, edit.y, w, h, 0, 0, w, h);
}
