# Changelog

## 1.2.0 · 2026-12-17

### Capture, redaction, and Shortcuts

- **Multi-display capture** — Fixed a crash when starting a screenshot on a Mac with multiple displays. Region detection follows the pointer across displays and selects only the part of a spanning window visible on the current display.
- **Multilingual redaction** — Improved detection of passwords, keys, and tokens when a label immediately follows Chinese, Japanese, or Korean text. Password detection also handles common OCR errors (`passwora`, `passw0rd`, and `passw0ra`) when the label has an explicit separator.
- **Shortcuts** — The Capture action now passes PNG data directly to the next action and cleans up its temporary file.
- **Privacy** — Open the privacy policy from Settings → About, even when no website is configured.

### Mac App Store sandbox support

- **Control selection** — QuanPaste uses visible edges to detect controls in the sandbox. Press Tab or use the scroll wheel to cycle through candidate regions.
- **Input permissions** — Automatic scrolling and Super Capture use optional Input Events access. Manual scrolling remains available without it.
- **Export folders and external editors** — QuanPaste remembers user-selected folders and apps across launches and follows renamed export folders.
- **Privacy** — Added localized guidance on screen recording, input permissions, and local storage.
- **Packaging** — Added sandbox tests, a privacy manifest, and signed installer checks that verify the app signature covers the localization files.

## 1.1.0 · 2026-12-17

- **Natural Region Auto-Targeting**: Automatically selects the most natural capture target while hovering (full window along title bars, window borders, and compact windows; nested modals, media, cards, and panes inside large windows) and prevents same-app dialogs or secondary windows from being swallowed by background windows.
- **Rounded Card, Pill & Web Detection**: Upgraded visual edge detection with full-ray run-length scanning, endpoint and max-gap continuity checks, and corner-arc/cap validation to accurately hug large rounded cards, widgets, pill controls, and dense web containers without merging stacked sibling controls or overflowing onto scrollbars.
- **Smarter `Tab` Tracking & Hover Performance**: Added batched 36-level Accessibility probing with scroll-viewport clipping and wrapper deduplication, preserved `Tab` granularity while moving the pointer within the same window, and introduced fail-fast border checks with frozen-screen spatial caching for responsive hover tracking.

### Mac App Store submission · 1.1.0 (11) · 2026-12-17

The [sandboxed build](docs/mac-app-store.md) submitted for review included the multi-display capture and multilingual redaction fixes made after the `v1.1.0` DMG release. Both fixes reached the DMG in 1.2.0.

## 1.0.0 · 2026-12-16

- **Multilingual Support & Localization**: Added Simplified Chinese, Traditional Chinese, and English interfaces, following the system language or selectable manually in **Settings → General**.
- **Inline Rich Text Annotation**: Edit text directly on the canvas with a searchable system font picker and per-range styling options.
- **Toolbar & Style Bar Redesign**: Streamlined the capture toolbar with an overflow menu and customizable tool layout; placed the color picker first in the secondary style bar with scroll/trackpad support for size and opacity adjustments.
- **Privacy Redaction & Permissions UI**: Redesigned the **Privacy & Permissions** tab and redaction rules sheet, expanding offline sensitive-data detection to 11 categories.
- **Native Window & Region Capture**: Preserved native transparent rounded corners on window captures and improved hover detection for windows and subviews.
- **Vertical Scrolling Capture**: Added a glass-style floating control bar with adaptive step planning, seamless manual scroll takeover, global shortcuts, and permission guidance when Auto-scroll is triggered without authorization (adapted to macOS 27 **Device Control and Data Access** labels and live permission checks).

## 0.8.0 · 2026-12-15

- **Annotation Pipeline**: Unified rendering across capture, scrolling capture, pins, whiteboards, and history; added polyline, numbered badges, loupe magnifier, arrow heads, per-tool brush tips, lasso multi-selection, and rotation for filters and redaction masks.
- **Capture & Scrolling**: Added delayed capture, repeat last region, active window, refresh (hold `F5` to repeat), whiteboard/transparent board modes, and rounded corner/border/shadow framing; added vertical scrolling capture with Auto and Manual stitching.
- **Desktop Pins**: Added re-editing, cropping, filters, multi-selection, grouping and ordering, color cards, drag-and-drop images, and optional session recovery.
- **Local Recognition & History Search**: Integrated on-device Apple Vision OCR and barcode/QR recognition, sensitive-data redaction, FTS5 full-text history search, and legacy database migration.
- **Customization & Automation**: Added global custom capture recipes, per-app hotkey exclusions, screen hot corners, menu bar actions, a single-instance CLI, and four macOS Shortcuts actions.

## 0.3.0 · 2026-12-14

- Added per-action shortcut recording, disabling, default restoration, and conflict detection supporting modifier combinations and `F1–F12`.
- Grouped screenshot history by date with adjustable thumbnail sizes, keyboard navigation, large preview, and retention limits.

## 0.2.0 · 2026-12-14

- Rebuilt on a native SwiftUI/AppKit architecture backed by system SQLite3 and statically linked `libwebp`.

## 0.1.0

- Initial release: menu bar screenshot capture, basic annotations, desktop pins, pixel color picker, and local history.
