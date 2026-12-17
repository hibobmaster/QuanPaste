import { repo } from "../release.ts";
import { p, ul, type LocaleMeta, type SiteCopy, type LegalCopy } from "./schema.ts";

const appleEula =
  "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/";
const applePrivacy = "https://www.apple.com/legal/privacy/";

export const meta: LocaleMeta = {
  code: "en",
  shortLabel: "EN",
  nativeName: "English",
};

export const siteCopy: SiteCopy = {
  nav: ["Workbench", "Specimens", "On macOS", "Keys & CLI", "Install"],
  menu: {
    capture: "Capture",
    color: "Color",
    pins: "Pins",
    pinsHidden: "Hidden",
    download: "Get DMG",
  },
  intro:
    "Native macOS menu bar utility for capture, markup, scrolling stitch, desktop pins, and offline redaction",
  desc: "QuanPaste stays in your macOS menu bar for quick captures, markup, desktop pins, solid-black redaction, and local history search. Everything runs on your Mac—no account, no cloud, and no telemetry.",
  colophon: "MACOS 14+ · APPLE SILICON · MIT OPEN SOURCE · FULLY LOCAL",
  title: ["Cut a piece off your screen.", "Pin it beside your work."],
  download: "Download for Mac",
  try: "Try the workbench",
  checksum: "SHA-256 checksum",
  free: "Free · MIT License",
  offline: "0 bytes sent",
  demo: "Interactive capture workbench",
  stageLabel: "FIG. 00 / LIVE CANVAS · CROP, MARKUP, AUTO-REDACT & PIN",
  snaps: ["Full canvas", "Window", "Credentials", "Checklist"],
  snapLabel: "Smart regions (Tab)",
  tools: [
    "Crop region (V)",
    "Rectangle (R)",
    "Arrow (A)",
    "Number badge (N)",
    "Solid black mask (X)",
    "Auto-detect sensitive info (Y)",
    "Undo (⌘Z)",
    "Pin to desktop (P)",
    "Save PNG (⌘S)",
    "Reset canvas",
  ],
  hints: [
    "Drag handles to crop, or press Tab to cycle detected window subviews.",
    "Drag inside the selection to draw a callout box.",
    "Drag from start to target inside the selection to draw an arrow.",
    "Click anywhere inside the selection to drop sequential badges 1, 2, 3.",
    "Drag over sensitive text to cover it in permanent solid black.",
    "4 sensitive items flagged: press Tab to step through, Enter or click a box to redact it, or click Y again to redact all.",
  ],
  redactAll: "Redact all",
  redactedDone:
    "Sensitive fields are now solid black pixels. Ready to pin or export PNG.",
  canvas: {
    winTitle: "QuanPaste — v1.0.0 Release Checklist.md",
    cardA: "DEPLOY CREDENTIALS",
    ownerLabel: "OWNER",
    emailLabel: "EMAIL",
    phoneLabel: "PHONE",
    tokenLabel: "TOKEN",
    hostLabel: "HOST",
    cardB: "PRE-FLIGHT CHECKS",
    check1: "Verify notarized arm64 DMG & SHA-256",
    check2: "Apple Vision local OCR (zh-Hans / zh-Hant / en)",
    check3: "Black out credentials before sharing",
    swatchTitle: "SWATCHES",
    status:
      "Native 16pt rounded corners  ·  Local text search  ·  0 bytes uploaded",
  },
  specimensHead: "Four everyday tools built right in",
  specimensSub:
    "Each interactive preview below mirrors how QuanPaste works on macOS—try scrolling, dragging the slider, pinning a card, or searching by keyword.",
  scrollLab: {
    index: "PLATE 01 / J",
    tag: "Vertical scrolling capture",
    title: "Auto-scrolls on its own. Hands control back the instant you scroll.",
    body: "Steps down adaptively while showing a live stitched tail beside your window. Touch the trackpad or mouse wheel at any moment to take over manually, pause, or undo the last strip.",
    autoBtn: "Start auto-scroll",
    pauseBtn: "Pause",
    undoBtn: "Undo strip",
    resetBtn: "Reset",
    modeIdle: "Idle · auto or scroll manually",
    modeAuto: "Auto-scrolling",
    modeManual: "Manual takeover",
    modeDone: "Reached bottom",
    tailTitle: "Live stitched tail",
    realBtn: "Watch Mac recording",
    docHeader: "CHANGELOG.md — Local log",
    entries: [
      {
        ver: "v1.0.0",
        tag: "CAPTURE",
        text: "Window & subview capture keeps native transparent corners; hold F5 to live-refresh.",
      },
      {
        ver: "v0.9.8",
        tag: "SCROLL",
        text: "Adaptive scroll step planner with immediate manual takeover and live tail preview.",
      },
      {
        ver: "v0.9.5",
        tag: "VISION",
        text: "On-device Apple Vision OCR (zh-Hans, zh-Hant, en), barcodes, and 11 redaction rules.",
      },
      {
        ver: "v0.9.2",
        tag: "PINS",
        text: "Floating pins with scroll resize, ⌥+scroll opacity, thumbnail crop, groups, and recovery.",
      },
      {
        ver: "v0.8.9",
        tag: "SEARCH",
        text: "Indexes text across your latest 100 captures locally so you can find any screenshot by keyword and re-edit.",
      },
      {
        ver: "v0.8.4",
        tag: "CLI",
        text: "Single-instance CLI and four built-in Apple Shortcuts actions for scripting.",
      },
    ],
  },
  redactLab: {
    index: "PLATE 02 / Y · K",
    tag: "Offline redaction & Vision OCR",
    title: "Blur can leak. Solid black pixels don’t.",
    body: "Apple Vision reads Chinese, English, and barcodes right on your Mac. Eleven local rules flag emails, phones, IDs, cards, IPs, and tokens, stamping permanent solid-black blocks that also update linked history and pins.",
    sliderLabel: "Compare original and redacted",
    before: "Original",
    after: "Solid black",
    cats: ["Email", "Phone", "Token", "IPv4"],
    realBtn: "Watch redaction recording",
  },
  pinLab: {
    index: "PLATE 03 / ⌥S · ⌥C",
    tag: "Floating pins & color cards",
    title: "Keep a reference in front instead of switching windows.",
    body: "Press ⌥S to float clipboard images, text snippets, or #RRGGBB swatches above every window. Scroll to resize, hold ⌥ and scroll for opacity, double-click to reset to 100%.",
    pinCodeBtn: "Pin this snippet",
    pinSwatchHint:
      "Click any swatch to pin it live (scroll to zoom, ⌥+scroll for opacity)",
    realBtn: "View desktop pins screenshot",
  },
  historyLab: {
    index: "PLATE 04 / ⌥R",
    tag: "Local history & text search",
    title: "Remember two words from last Tuesday’s screenshot?",
    body: "Keeps your last 100 captures and their recognized text right on your Mac. Press ⌥R, hit ⌘F to find a screenshot by words inside it, then reopen to edit or export as PNG, JPEG, or WebP.",
    placeholder: "Try searching: arm64, ops, FrameStyle, #2354F5…",
    none: "No local captures match that query",
    reopen: "Reopen in workbench",
    storage:
      "~/Library/Application Support/QuanPaste/ · Stored locally unencrypted · 100 captures default",
    items: [
      {
        id: "release",
        title: "v1.0.0-release-checklist.png",
        meta: "1200 × 760 · PNG · 2m ago",
        ocr: "QuanPaste Release Checklist ops@studio-north.example arm64 notarized DMG Apple Vision OCR SQLite FTS5",
        preview: "Credentials · ops@studio-north.example · arm64 DMG",
        action: "editor",
      },
      {
        id: "frame",
        title: "FrameStyle-pin-config.png",
        meta: "680 × 410 · WebP · 1h ago",
        ocr: "let config = FrameStyle(radius: 16, border: 0, shadow: true) Scroll to resize opacity #3B82F6",
        preview: "let config = FrameStyle(radius: 16, shadow: true)",
        action: "pin",
      },
      {
        id: "palette",
        title: "ui-palette-check.png",
        meta: "540 × 320 · PNG · Yesterday",
        ocr: "#2354F5 #E84825 #0F766E rgb(35, 84, 245) hsl(226, 91%, 55%) Color Card Swatch",
        preview: "#2354F5 · #E84825 · #0F766E · RGB / HSL",
        action: "color",
      },
      {
        id: "cli",
        title: "terminal-cli-capture.png",
        meta: "1024 × 512 · JPEG · 3d ago",
        ocr: "QuanPaste capture --scroll --output page.png ocr --file receipt.png history --search invoice exit code 0",
        preview: "QuanPaste capture --scroll · ocr · history --search",
        action: "cli",
      },
    ],
  },
  gallery: {
    index: "CONTACT SHEET / REAL MACOS APP",
    title: "Unedited macOS captures",
    sub: "Click any frame to inspect full-size screenshots and recordings from the native Mac app.",
    frames: [
      {
        file: "capture-annotate.png",
        code: "01 / MARKUP",
        title: "Rounded window & inline rich text",
        desc: "Native window corners with numbered callouts, arrows, and rich text.",
      },
      {
        file: "scroll-capture.gif",
        code: "02 / SCROLL",
        title: "Vertical scrolling capture (GIF)",
        desc: "Adaptive auto-scroll with live stitched tail preview.",
      },
      {
        file: "pin-desktop.png",
        code: "03 / PINS",
        title: "Desktop pins & color cards",
        desc: "Floating code reference and live color cards over workspace.",
      },
      {
        file: "sensitive-redaction.gif",
        code: "04 / REDACT",
        title: "Offline redaction (GIF)",
        desc: "Local detection across 11 categories with Tab review and solid black bars.",
      },
    ],
  },
  ref: {
    index: "REFERENCE / KEYS & AUTOMATION",
    title: "Shortcuts, CLI & Apple Shortcuts",
    tabGlobal: "Global shortcuts",
    tabEditor: "Editor keys",
    globalKeys: [
      {
        key: "⌥ A",
        label: "Start capture (click candidate, Tab or scroll to cycle)",
      },
      { key: "⌥ S", label: "Pin clipboard image, text, or #RRGGBB swatch" },
      { key: "⌥ H", label: "Hide or restore all floating pins" },
      {
        key: "⌥ C",
        label: "Screen color picker (arrows nudge 1px, C copies)",
      },
      { key: "⌥ R", label: "Open local history (⌘F focuses search)" },
    ],
    editorKeys: [
      { key: "V / ⌥ drag", label: "Select & move / ⌥-drag freehand lasso" },
      { key: "R · O · U", label: "Rectangle, ellipse, rounded rectangle" },
      { key: "A · L · D", label: "Arrow, line, polyline" },
      {
        key: "T · N · G",
        label: "Inline rich text, number badge, loupe magnifier",
      },
      {
        key: "X · Y · K",
        label: "Solid mask, auto-detect redaction, local OCR",
      },
      {
        key: "J · P · F5",
        label: "Scroll capture, pin to desktop, live refresh",
      },
    ],
    cliTitle: "Single-instance CLI",
    cliCopy: "Copy snippet",
    cliCopied: "Copied",
    cliExit:
      "Exit codes: 0 ok · 1 error · 2 usage · 3 cancelled · 4 no permission · 5 busy",
    shortcutsTitle: "Built-in Apple Shortcuts",
    shortcuts: [
      { name: "Capture with QuanPaste", io: "Interactive → PNG file" },
      { name: "Pin an image with QuanPaste", io: "Image file → Desktop pin" },
      { name: "Pick a color with QuanPaste", io: "Screen point → HEX text" },
      {
        name: "Recognize text with QuanPaste",
        io: "Image or region → Plain text",
      },
    ],
  },
  install: {
    index: "INSTALL & PERMISSIONS",
    title: "Setup & permissions",
    steps: [
      {
        n: "01",
        head: "Drop into Applications",
        body: "Open the DMG, drag QuanPaste.app into /Applications, and launch it (quit any older version first). Verify with shasum -a 256 -c if desired.",
      },
      {
        n: "02",
        head: "Screen Recording: pixels only, no audio",
        body: "Click the QuanPaste menu bar icon and open Settings → Privacy & Permissions. macOS labels it “Screen & System Audio Recording”, but QuanPaste captures pixels only and never records audio.",
      },
      {
        n: "03",
        head: "Accessibility: optional",
        body: "Used only for automatic window detection, Super Capture, and Auto-scroll (labeled “Device Control and Data Access” on macOS 27+). Manual crop and manual scroll work without it.",
      },
    ],
    privacyBox:
      "Local storage note: history, OCR index, and pin snapshots live unencrypted in ~/Library/Application Support/QuanPaste/. Always use solid-black redaction and verify exports before sharing.",
    latest: "All GitHub releases",
    changes: "Changelog",
    issues: "Issues",
  },
  eyedropper: {
    title: "Color picker (⌥C)",
    copy: "Copy",
    copied: "Copied",
    pin: "Pin card",
  },
  pinControls: {
    move: "Move pin",
    collapse: "Collapse or expand",
    close: "Close",
    tip: "Scroll resize · ⌥+scroll opacity · Dbl-click 100%",
  },
  privacy: "Privacy Policy",
  terms: "Terms of Use",
  close: "Close",
  footer: {
    summary:
      "Native macOS menu bar utility for capture, markup, scrolling stitch, and desktop pins.",
    colProduct: "App",
    colProject: "Project",
    colLegal: "Legal",
    downloadDmg: "Download DMG",
    releases: "Releases",
    changelog: "Changelog",
    github: "GitHub",
    issues: "Issues",
    notices: "Third-Party Notices",
    home: "Home",
    copyright: "© 2026 bobmaster · Open source under the",
    licenseWord: "MIT License",
    note: "Fully local · No account · No telemetry",
  },
};

export const legalCopy: LegalCopy = {
  privacy: {
    meta: "Effective & last updated: December 17, 2026 · Scope: QuanPaste for macOS & website · Developer: bobmaster",
    lead: "This Privacy Policy explains how QuanPaste handles information on your Mac, why specific macOS permissions are requested, and how you can revoke access or delete locally stored data at any time.",
    sections: [
      {
        title: "1. Data Collection Overview",
        blocks: [
          p(
            "QuanPaste runs entirely offline on your Mac and requires no account. We do not collect, transmit, share, or sell your screenshots, clipboard contents, OCR or barcode results, sampled colors, search history, or usage analytics.",
          ),
          p(
            `The app contains no third-party analytics, advertising SDKs, crash-reporting trackers, or cross-app tracking code. If you opt in to sharing macOS diagnostics with Apple in System Settings, Apple processes that data under the <a href="${applePrivacy}">Apple Privacy Policy</a>; we receive only anonymized crash reports if Apple provides them.`,
          ),
        ],
      },
      {
        title: "2. On-Device Processing & Use of Data",
        blocks: [
          p(
            "Screen capture, annotation, vertical stitching, floating pins, Apple Vision OCR and barcode reading, and sensitive-data detection all happen locally on your Mac solely to carry out actions you initiate.",
          ),
          p(
            "When you pin from the clipboard, open a file, or invoke the CLI or Shortcuts actions, QuanPaste reads only the clipboard item or file you explicitly supply. When you copy, export, or open an image in another app, the resulting output is governed by the destination or third-party app you choose.",
          ),
        ],
      },
      {
        title: "3. macOS Permissions & Revoking Access",
        blocks: [
          p(
            "QuanPaste requests macOS permissions only for the features that require them:",
          ),
          ul([
            "<strong>Screen &amp; System Audio Recording</strong>: Required for region/window capture, screen color picking, scrolling capture, and area OCR. Although macOS includes audio in this permission label, QuanPaste reads screen pixels only and never records or accesses audio.",
            "<strong>Accessibility</strong> (labeled <strong>Device Control and Data Access</strong> on macOS 27+): Optional. Used only for automatic window and UI control detection, Super Capture gestures, and Auto-scroll. Manual region capture and manual scrolling work without this permission.",
          ]),
          p(
            "You can revoke either permission at any time in macOS System Settings → Privacy & Security. Revoking a permission disables only the features that depend on it.",
          ),
        ],
      },
      {
        title: "4. Local Retention, Storage & Deletion",
        blocks: [
          p(
            "By default, QuanPaste stores your most recent 100 finished captures—along with optional editable originals, the local text search index, and pin recovery snapshots if enabled—inside <code>~/Library/Application Support/QuanPaste/</code>. These files are not separately encrypted by the app; we recommend enabling macOS FileVault to protect local disk storage.",
          ),
          p(
            "Because all data stays solely on your Mac, you can manage retention or erase everything directly:",
          ),
          ul([
            "From the QuanPaste menu bar icon, open <strong>Settings → History</strong> to change the retention limit (50, 100, 200, or 500 items), delete individual captures, or clear all history. Turning off history stops new entries from being saved without automatically deleting prior ones.",
            "Disabling local text search clears the OCR search index immediately. Disabling pin session recovery clears saved pin recovery snapshots.",
            "To remove all app data permanently, quit QuanPaste, move the app to the Trash, and delete <code>~/Library/Application Support/QuanPaste/</code>. Files you exported elsewhere must be deleted separately. Because we never receive a copy of your data, we cannot access or remotely delete it.",
          ]),
        ],
      },
      {
        title: "5. Children’s Privacy",
        blocks: [
          p(
            "QuanPaste does not collect personal information from anyone, including children under 13 (or the equivalent minimum age in your jurisdiction).",
          ),
        ],
      },
      {
        title: "6. Website & Third-Party Links",
        blocks: [
          p(
            "This website uses no analytics scripts, advertising cookies, or third-party trackers. It stores only your language choice in browser <code>localStorage</code>, which you can clear anytime in browser settings. Interactive demos on the page use fictional sample content strictly in memory and never access your screen or local files.",
          ),
          p(
            "Our static web host may process standard server request logs (such as IP addresses and timestamps) to deliver pages and prevent abuse. Visiting GitHub to download releases or submit issues is governed by GitHub’s Privacy Statement.",
          ),
        ],
      },
      {
        title: "7. Changes to This Policy & Contact",
        blocks: [
          p(
            "If our practices or applicable requirements change, we will update this page and revise the effective date above. Any material change affecting permissions or data handling will also be noted in the release notes.",
          ),
          p(
            `If you have questions about this Privacy Policy or need support, contact the developer (bobmaster) via the public issue tracker—please omit personal information or unredacted screenshots from public posts: <a href="${repo}/issues">GitHub Issues ↗</a>`,
          ),
        ],
      },
    ],
  },
  terms: {
    meta: "Effective & last updated: December 17, 2026 · Scope: QuanPaste for macOS & website · Developer: bobmaster",
    lead: "These Terms of Use apply to the QuanPaste macOS application, its command-line interface, Apple Shortcuts actions, and this website. By downloading or using QuanPaste, you agree to the terms below.",
    sections: [
      {
        title: "1. Scope & Relationship to Apple’s Standard EULA",
        blocks: [
          p(
            `If you download QuanPaste from the Mac App Store, your license to the app is governed by Apple’s <a href="${appleEula}">Licensed Application End User License Agreement (Standard EULA)</a>. These website terms supplement rather than replace Apple’s Standard EULA. Apple is not a party to these terms and has no obligation to provide maintenance or support for this website or non-App Store builds.`,
          ),
        ],
      },
      {
        title: "2. Open-Source License & Third-Party Software",
        blocks: [
          p(
            `QuanPaste’s source code is open source under the MIT License; copies or derivative distributions must retain the copyright and permission notices. Incorporated third-party software (including statically linked libwebp under the BSD-3-Clause license) remains subject to its respective terms. See the <a href="${repo}/blob/main/LICENSE">MIT License</a> and <a href="${repo}/blob/main/THIRD_PARTY_NOTICES.md">Third-Party Notices</a>.`,
          ),
        ],
      },
      {
        title: "3. Acceptable Use & Output Verification",
        blocks: [
          p(
            "You may use QuanPaste only with content you have the right to capture, annotate, recognize, and share, in compliance with applicable laws and third-party privacy, copyright, and confidentiality obligations.",
          ),
          p(
            "Local OCR, barcode reading, vertical scroll stitching, and automatic sensitive-data detection are assistive tools. Because layout, fonts, resolution, and scrolling behavior vary, automated results can miss items or introduce artifacts. Always inspect exported files before sharing and confirm that sensitive details are covered with permanent solid black rather than blur or mosaic.",
          ),
        ],
      },
      {
        title: "4. Local Backups & Website Demos",
        blocks: [
          p(
            "History captures, editable originals, and pin snapshots live solely on your Mac with no cloud sync or remote recovery. Keep independent backups of important material. Interactive demos on this website illustrate behavior using fictional examples and do not guarantee identical results across every third-party macOS app.",
          ),
        ],
      },
      {
        title: "5. Disclaimer of Warranties & Limitation of Liability",
        blocks: [
          p(
            "To the maximum extent permitted by applicable law, QuanPaste and this website are provided “as is” and “as available,” without warranties of any kind, express or implied, including implied warranties of merchantability, fitness for a particular purpose, and non-infringement. To the extent permitted by law, the developer is not liable for indirect, incidental, or consequential damages, local data loss, or inadvertent disclosure of unredacted content.",
          ),
          p(
            "Nothing in these terms limits statutory consumer rights that cannot lawfully be waived in your jurisdiction.",
          ),
        ],
      },
      {
        title: "6. Updates to These Terms & Contact",
        blocks: [
          p(
            "We may revise these Terms of Use as the app or its distribution channels evolve, updating the effective date above. Continued use of QuanPaste or this website after changes are posted constitutes acceptance of the updated terms.",
          ),
          p(
            `For support or legal inquiries, contact bobmaster via the project’s public issue tracker (please avoid posting personal data or sensitive screenshots): <a href="${repo}/issues">GitHub Issues ↗</a>`,
          ),
        ],
      },
    ],
  },
};
