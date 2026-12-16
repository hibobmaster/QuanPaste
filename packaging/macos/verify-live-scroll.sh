#!/bin/bash
# Requires screen recording, Accessibility, event access and an unlocked display.
# Keep the foreground test window unobstructed. No permission skips in this check.
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=packaging/macos/version.sh
source packaging/macos/version.sh
require_arm64
validate_bundle_id
app=${1:-"$(cat build/last-verify)/QuanVerify.app"}
codesign --verify --deep --strict "$app"
work=$(mktemp -d "$PWD/build/scroll-test.XXXXXXXX")
pid=
stop_receiver() {
  if [[ -n "$pid" ]]; then
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    pid=
  fi
}
cleanup() {
  stop_receiver
  rm -rf "$work"
}
trap cleanup EXIT
name=QPScrollReceiver
bundle="$work/$name.app"
mkdir -p "$bundle/Contents/MacOS"
xcrun swiftc -swift-version 6 -target arm64-apple-macosx14.0 packaging/macos/fixtures/ScrollReceiver.swift \
  -o "$bundle/Contents/MacOS/$name"
cat >"$bundle/Contents/Info.plist" <<PLIST
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundleIdentifier</key><string>${QUANPASTE_BUNDLE_ID}.test.$name</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
codesign -f -s - "$bundle"
for mode in auto toolbar split stall focus cover; do
  log="$work/$mode"
  echo "Checking native $mode"
  "$bundle/Contents/MacOS/$name" "--$mode" >"$log.events" &
  pid=$!
  for ((i=0;i<100;i++)); do
    if grep -q '^ready ' "$log.events"; then break; fi
    sleep 0.05
  done
  if ! grep -q "^ready pid=$pid " "$log.events"; then
    cat "$log.events" >&2
    echo "Receiver failed to take focus before $mode" >&2
    exit 1
  fi
  open -ngW "$app" --stdout "$log.out" --stderr "$log.err" \
    --args --verify-workflow --scroll-receiver "$pid" "$mode"
  stop_receiver
  cat "$log.out" "$log.err" "$log.events"
  grep -Fq "PASS native $mode" "$log.out"
  grep -Fxq "Workflow OK" "$log.out"
  case "$mode" in
    auto|toolbar|split) expected=9; grep -Fxq 'position=1200.0' "$log.events" ;;
    stall) expected=3; [[ $(grep -c 'blocked=true' "$log.events") == 3 ]] ;;
    focus|cover) expected=1 ;;
  esac
  window=$(sed -n 's/^ready .*window=\([0-9]*\) .*/\1/p' "$log.events")
  [[ -n "$window" && $(grep -c '^wheel ' "$log.events") == "$expected" ]]
  [[ $(grep -c "^wheel window=$window dy=-212 " "$log.events") == "$expected" ]]
done
