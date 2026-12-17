export const LEGAL_DOCUMENTS = ["privacy", "terms"] as const;
export type LegalDocument = (typeof LEGAL_DOCUMENTS)[number];

export interface LocaleMeta {
  code: string;
  shortLabel: string;
  nativeName: string;
}

export interface SiteCopy {
  nav: [string, string, string, string, string];
  menu: {
    capture: string;
    color: string;
    pins: string;
    pinsHidden: string;
    download: string;
  };
  intro: string;
  desc: string;
  colophon: string;
  title: [string, string];
  download: string;
  try: string;
  checksum: string;
  free: string;
  offline: string;
  demo: string;
  stageLabel: string;
  snaps: [string, string, string, string];
  snapLabel: string;
  tools: [
    string,
    string,
    string,
    string,
    string,
    string,
    string,
    string,
    string,
    string,
  ];
  hints: [string, string, string, string, string, string];
  redactAll: string;
  redactedDone: string;
  canvas: {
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
  };
  specimensHead: string;
  specimensSub: string;
  scrollLab: {
    index: string;
    tag: string;
    title: string;
    body: string;
    autoBtn: string;
    pauseBtn: string;
    undoBtn: string;
    resetBtn: string;
    modeIdle: string;
    modeAuto: string;
    modeManual: string;
    modeDone: string;
    tailTitle: string;
    realBtn: string;
    docHeader: string;
    entries: Array<{ ver: string; tag: string; text: string }>;
  };
  redactLab: {
    index: string;
    tag: string;
    title: string;
    body: string;
    sliderLabel: string;
    before: string;
    after: string;
    cats: [string, string, string, string];
    realBtn: string;
  };
  pinLab: {
    index: string;
    tag: string;
    title: string;
    body: string;
    pinCodeBtn: string;
    pinSwatchHint: string;
    realBtn: string;
  };
  historyLab: {
    index: string;
    tag: string;
    title: string;
    body: string;
    placeholder: string;
    none: string;
    reopen: string;
    storage: string;
    items: Array<{
      id: string;
      title: string;
      meta: string;
      ocr: string;
      preview: string;
      action: "editor" | "pin" | "color" | "cli";
    }>;
  };
  gallery: {
    index: string;
    title: string;
    sub: string;
    frames: Array<{
      file: string;
      code: string;
      title: string;
      desc: string;
    }>;
  };
  ref: {
    index: string;
    title: string;
    tabGlobal: string;
    tabEditor: string;
    globalKeys: Array<{ key: string; label: string }>;
    editorKeys: Array<{ key: string; label: string }>;
    cliTitle: string;
    cliCopy: string;
    cliCopied: string;
    cliExit: string;
    shortcutsTitle: string;
    shortcuts: Array<{ name: string; io: string }>;
  };
  install: {
    index: string;
    title: string;
    steps: Array<{ n: string; head: string; body: string }>;
    privacyBox: string;
    latest: string;
    changes: string;
    issues: string;
  };
  eyedropper: {
    title: string;
    copy: string;
    copied: string;
    pin: string;
  };
  pinControls: {
    move: string;
    collapse: string;
    close: string;
    tip: string;
  };
  privacy: string;
  terms: string;
  close: string;
  footer: {
    summary: string;
    colProduct: string;
    colProject: string;
    colLegal: string;
    downloadDmg: string;
    releases: string;
    changelog: string;
    github: string;
    issues: string;
    notices: string;
    home: string;
    copyright: string;
    licenseWord: string;
    note: string;
  };
}

export type LegalBlock =
  | { type: "p"; html: string }
  | { type: "ul"; items: string[] };

export interface LegalSection {
  title: string;
  blocks: LegalBlock[];
}

export interface LegalDocContent {
  meta: string;
  lead: string;
  sections: LegalSection[];
}

export interface LegalCopy {
  privacy: LegalDocContent;
  terms: LegalDocContent;
}

export const p = (html: string): LegalBlock => ({ type: "p", html });
export const ul = (items: string[]): LegalBlock => ({ type: "ul", items });
