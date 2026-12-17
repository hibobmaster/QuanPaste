<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/icon-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/icon-light.png">
  <img src="docs/assets/icon-light.png" width="96" height="96" alt="QuanPaste icon">
</picture>

# QuanPaste

**Native macOS menu bar screenshot, annotation, vertical scrolling capture, desktop pin, offline redaction, and local OCR utility.**

100% offline — no account, no telemetry, no cloud services.

**English** · [简体中文](README_zh.md)

[![CI](https://github.com/hibobmaster/QuanPaste/actions/workflows/mac.yml/badge.svg)](https://github.com/hibobmaster/QuanPaste/actions/workflows/mac.yml)
[![Release](https://img.shields.io/github/v/release/hibobmaster/QuanPaste?display_name=tag)](https://github.com/hibobmaster/QuanPaste/releases/latest)
[![Platform](https://img.shields.io/badge/macOS-14%2B%20(Apple%20Silicon)-000000?logo=apple&logoColor=white)](https://github.com/hibobmaster/QuanPaste/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

[Download Latest Release](https://github.com/hibobmaster/QuanPaste/releases/latest) · [Changelog](CHANGELOG.md) · [Third-Party Notices](THIRD_PARTY_NOTICES.md) · [Issues](https://github.com/hibobmaster/QuanPaste/issues)

</div>

## Showcase

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/capture-annotate.png" alt="Rounded window capture and rich text annotation">
      <br>
      <sub><b>Rounded Window Capture &amp; Rich Annotation</b> — Auto-detected windows with native corners, numbered badges, shapes, arrows, and inline rich text.</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/scroll-capture.gif" alt="Vertical scrolling capture with live tail preview">
      <br>
      <sub><b>Vertical Scrolling Capture</b> — Adaptive auto-scroll, seamless manual scroll takeover, and real-time stitched tail preview.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/pin-desktop.png" alt="Floating desktop pins and color cards">
      <br>
      <sub><b>Floating Desktop Pins &amp; Color Cards</b> — Pin screenshots, snippets, and live <code>#RRGGBB</code> / <code>RGB</code> / <code>HSL</code> color cards above your workspace.</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/sensitive-redaction.gif" alt="Offline sensitive information detection and solid redaction">
      <br>
      <sub><b>Offline Sensitive Info Redaction</b> — On-device detection across 11 sensitive categories with solid black masks and <code>Tab</code>-key review.</sub>
    </td>
  </tr>
</table>

## Features

- **Capture & Native Rounded Corners**: Automatically detects windows and UI subviews while preserving native transparent rounded corners; supports active window, repeat last region, fixed dimensions, whiteboard/transparent board modes, hold-`F5` continuous refresh, Super Capture modifier drag, and countdown timer capture.
- **Annotation & Inline Rich Text**: Customizable capture toolbar and overflow menu; supports rectangle, ellipse, rounded rectangle, arrow, line, polyline, brush, highlighter, numbered badge, loupe magnifier, mosaic, blur, solid black redaction, and canvas inline rich text with a searchable system font picker. The style bar puts the color picker first, supports scroll/trackpad adjustment for stroke size and opacity, and pairs with freehand lasso multi-selection and re-editing.
- **Vertical Scrolling Capture**: Supports Auto and Manual scrolling modes, adaptive step planning, live tail preview, pause/undo, and seamless manual takeover when scrolling with a trackpad or mouse wheel; prompts to grant access if Auto-scroll is triggered without permission.
- **Local OCR, Barcodes & Sensitive Redaction**: Powered by Apple Vision for on-device Simplified Chinese, Traditional Chinese, and English OCR plus QR/barcode recognition; automatically detects 11 categories of sensitive data offline and applies permanent solid black masks (updates linked history and pins on confirmation).
- **Floating Desktop Pins & Groups**: Scroll to resize and `⌥` + scroll to adjust opacity; supports permanent or thumbnail crop, rotate, flip, grayscale/invert filters, color cards, multi-select batch actions, pin groups, click-through restoration, and optional session recovery.
- **Local History & Full-Text Search**: Indexes captured text locally using SQLite + FTS5, keeping the latest 100 finished captures by default with instant keyword search, re-editing, and export to PNG, JPEG, or WebP.
- **Multilingual UI & Automation**: Built-in English, Simplified Chinese, and Traditional Chinese interfaces; supports custom global capture recipes, per-app/path hotkey exclusions, screen hot corners, single-instance CLI, and macOS Apple Shortcuts.

## Download & Installation

1. Download the latest `.dmg` (and optional `.sha256` checksum) from [GitHub Releases](https://github.com/hibobmaster/QuanPaste/releases/latest).
   ```bash
   shasum -a 256 -c QuanPaste-*.dmg.sha256
   ```
2. Open the DMG, drag `QuanPaste.app` into **Applications** (`/Applications`), and launch it (quit any running older version before upgrading).
   > **Note:** If you download an ad-hoc signed build (when Developer ID signing credentials are not configured on a release), macOS Gatekeeper may block the first launch; allow it in **System Settings → Privacy & Security**.
3. Open **Settings** from the **Q** menu bar icon and check **Privacy & Permissions**:
   - **Screen & System Audio Recording**: Used for screenshots, color picking, scrolling capture, and region OCR (QuanPaste captures pixels only and never records audio).
   - **Accessibility** (labeled **Device Control and Data Access** on macOS 27+): Used for automatic window/control detection, Super Capture gestures, and Auto-scroll. Manual region selection and manual scrolling still work without it.
4. **Privacy Note**: History images, OCR text, and pin recovery snapshots are stored locally in `~/Library/Application Support/QuanPaste/` (unencrypted). Always use **solid black redaction** rather than blur or mosaic before sharing sensitive material.

## Keyboard Shortcuts

| Default Global Shortcut | Action |
|---|---|
| `⌥A` | Capture (drag to select, click candidate, `Tab` or scroll to cycle candidates) |
| `⌥S` | Pin clipboard image, image file, text, or `#RRGGBB` color card |
| `⌥H` | Hide or show all pinned windows |
| `⌥C` | Screen color picker (click, `C`, or `Return` to copy; arrow keys for 1px nudge) |
| `⌥R` | Open History (`⌘F` to focus search) |

<details>
<summary>Editor Keyboard Shortcuts</summary>

| Key | Action | Key | Action |
|---|---|---|---|
| `V` | Move / Select (`⌥` drag for lasso) | `R` / `O` / `U` | Rectangle, Ellipse, Rounded rectangle |
| `A` / `L` / `D` | Arrow, Line, Polyline | `B` / `H` / `E` | Brush, Highlighter, Eraser |
| `T` / `N` | Text, Number badge | `G` | Magnifier (Loupe) |
| `M` / `F` | Mosaic, Blur | `X` / `Y` | Solid black mask, Auto-detect sensitive data |
| `I` / `F5` | Dimensions & aspect ratio, Refresh screen | `K` / `J` | Recognize text & codes, Scrolling capture |
| `⌘Z` / `⇧⌘Z` | Undo, Redo | `P` | Pin to desktop |
| `Return` / `⌘C` | Copy screenshot | `⌘S` / `⇧⌘S` | Save as, Quick save |
| `⌥⌘C` / `⌘E` | Copy image and file, Open in external app | `Esc` | Cancel current action or exit |

</details>

## CLI & Apple Shortcuts

Once installed, call the single-instance CLI via `/Applications/QuanPaste.app/Contents/MacOS/QuanPaste` (exit codes: `0` success, `1` failed, `2` usage error, `3` cancelled, `4` screen recording permission required, `5` another capture is active):

```bash
bin="/Applications/QuanPaste.app/Contents/MacOS/QuanPaste"
"$bin" --help
"$bin" --version
"$bin" capture [--scroll] [--output screenshot.png]
"$bin" pin [--file screenshot.png]
"$bin" color --format hex
"$bin" ocr [--file screenshot.png]
"$bin" history --search "keyword"
"$bin" --settings
```

macOS **Shortcuts** exposes four built-in actions:

| Action | Input | Output |
|---|---|---|
| `Capture with QuanPaste` | Interactive capture & confirm | PNG file |
| `Pin an image with QuanPaste` | Image file | Image file (displays desktop pin) |
| `Pick a color with QuanPaste` | On-screen point selection | HEX text |
| `Recognize text with QuanPaste` | Image file (leave empty to select interactively) | Plain text |

## Building from Source

### Requirements

- **Apple Silicon (`arm64`) Mac** running **macOS 14 or later**
- **Xcode 27.2 or later** — required for **Swift 6.4** (`swift-tools-version: 6.4` in [Package.swift](Package.swift)) and an `actool` supporting Icon Composer `.icon` bundles (`packaging/macos/icons.sh` compiles `design/icons/QuanPaste.icon`, which requires Xcode 26+ for `.icon` format support and Xcode 27.2+ for the full project toolchain)
- Optional: `shellcheck` (`brew install shellcheck`) for `make lint`

### Build & Test Commands

```bash
make bootstrap
make test
make build-local
```

Common development targets:

- `make build-dev` (or `make build`): Signs with a local `Apple Development` certificate to preserve macOS permissions across rebuilds; if you do not have a local development certificate, use `make build-local` for an ad-hoc signed DMG.
- `make build-sandbox` builds and tests a sandboxed development app, and `make build-mas` packages a signed Mac App Store `.pkg`. See the [Mac App Store testing and submission guide](docs/mac-app-store.md).
- `make build-release` signs and notarizes the DMG using `SIGN_IDENTITY` and `NOTARY_PROFILE`. If you saved the profile with `notarytool store-credentials --keychain`, set `NOTARY_KEYCHAIN` to the same keychain path.
- `make verify-localizations` runs the test suite and checks each language discovered in `Sources/Quan/Resources/*.lproj`. The app declares these languages in `CFBundleLocalizations`, excluding `Base`.
- `make lint`: Runs `swift format lint --strict` and `shellcheck`.
- Override the bundle identifier (default `com.bobmaster.quanpaste`) when building from a fork or with a personal signing team:

```bash
QUANPASTE_BUNDLE_ID=com.example.quanpaste make build-local
```

<details>
<summary>Automated Tag Releases</summary>

Pushing a tag matching `v*` (or running `workflow_dispatch` on [release.yml](.github/workflows/release.yml)) verifies that the tag matches `packaging/macos/version.sh`, builds and tests the app, verifies localizations, extracts release notes from [CHANGELOG.md](CHANGELOG.md), and publishes the DMG + `.sha256` to GitHub Releases.

- If all six Apple signing/notarization Secrets (`APPLE_DEVELOPER_ID_CERTIFICATE_P12`, `APPLE_DEVELOPER_ID_CERTIFICATE_PASSWORD`, `SIGN_IDENTITY`, `APPLE_NOTARY_KEY_P8`, `APPLE_NOTARY_KEY_ID`, `APPLE_NOTARY_ISSUER_ID`) are configured, it builds a Developer ID signed & Apple notarized `QuanPaste-<version>-macos-arm64.dmg`.
- Otherwise, it automatically falls back to building and publishing an ad-hoc signed `QuanPaste-<version>-macos-arm64-adhoc.dmg`.

</details>

## License & Acknowledgments

- QuanPaste is open source under the [MIT License](LICENSE). Source code and releases are hosted on [GitHub](https://github.com/hibobmaster/QuanPaste); bug reports and feature requests are welcome via [Issues](https://github.com/hibobmaster/QuanPaste/issues).
- WebP encoding and decoding use statically linked [libwebp](https://chromium.googlesource.com/webm/libwebp) (BSD-3-Clause). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for complete third-party license notices.
