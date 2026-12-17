#!/bin/bash
# Run against an idle sandbox build with the five default Option shortcuts.
set -euo pipefail
cd "$(dirname "$0")/../.."
app="$(cat build/last-sandbox)/QuanPaste.app"
codesign --verify --deep --strict "$app"
work=$(mktemp -d "$PWD/build/sandbox-input.XXXXXXXX")
name=QPScrollReceiver
# Reuse the same receiver for repeated runs of this sandbox build.
# Rebuilding at a different path can trigger another macOS permission dialog.
bundle="$PWD/build/sandbox-receiver/$name.app"
if [[ ! -x "$bundle/Contents/MacOS/$name" || packaging/macos/fixtures/ScrollReceiver.swift -nt "$bundle/Contents/MacOS/$name" ]]; then
mkdir -p "$bundle/Contents/MacOS"
xcrun swiftc -swift-version 6 -target arm64-apple-macosx14.0 packaging/macos/fixtures/ScrollReceiver.swift \
  -o "$bundle/Contents/MacOS/$name"
cat >"$bundle/Contents/Info.plist" <<PLIST
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundleIdentifier</key><string>com.bobmaster.quanpaste.test.$name</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
codesign -f -s - "$bundle"
fi
codesign --verify --strict "$bundle"
"$bundle/Contents/MacOS/$name" >"$work/events" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
for ((i=0; i<100; i++)); do
  if grep -q "^ready pid=$pid " "$work/events"; then break; fi
  sleep 0.05
done
grep -q "^ready pid=$pid " "$work/events"
echo "Logs: $work"
if [[ "${1:-}" == --auto ]]; then
  open -ngW --env "QP_TEST_RECEIVER=$pid" --env QP_TEST_AUTO=1 --stdout "$work/result" --stderr "$work/error" "$app"
  cat "$work/result" "$work/error"
  grep -Fxq 'position=1200.0' "$work/events"
  grep -Fxq 'PASS automatic scroll' "$work/result"
  exit 0
fi
echo "Once the green outline is visible, scroll slowly through all 40 rows."
echo "With the test page focused, press Option + A, S, H, C and R within three minutes."
open -ngW --env "QP_TEST_RECEIVER=$pid" --stdout "$work/result" --stderr "$work/error" "$app"
cat "$work/result" "$work/error"
grep -Fxq 'position=1200.0' "$work/events"
grep -q '^PASS manual ' "$work/result"
grep -Fxq 'PASS all five global shortcuts' "$work/result"
