#!/bin/bash
# Exercise only a development-signed build. All UI checks use disposable state.
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=packaging/macos/version.sh
source packaging/macos/version.sh
app="$(cat build/last-dev)/QuanPaste.app"
bin="$app/Contents/MacOS/QuanPaste"
dmg="build/QuanPaste-$QUANPASTE_VERSION-development.dmg"
bash packaging/macos/check.sh "$app" "$dmg"
codesign --verify --deep --strict "$app"
codesign --verify --strict "$dmg"
codesign -dv --verbose=2 "$app" 2>&1 | grep '^Authority=Apple Development: ' >/dev/null
hdiutil verify "$dmg"
(cd build && shasum -a 256 -c "${dmg##*/}.sha256")
if [[ -n "${QUANPASTE_REFERENCE_APP:-}" ]]; then
  requirement() { codesign -dr- "$1" 2>&1 | sed -n 's/^designated => //p'; }
  old=$(requirement "$QUANPASTE_REFERENCE_APP")
  [[ -n "$old" && "$old" == "$(requirement "$app")" ]]
  echo "Development signing requirement matches the reference app."
fi
mountpoint=$(mktemp -d "$PWD/build/mount.XXXXXXXX")
cleanup() {
  if [[ -d "$mountpoint/QuanPaste.app" ]]; then hdiutil detach "$mountpoint"; fi
  if [[ -d "$mountpoint" ]]; then rmdir "$mountpoint"; fi
}
trap cleanup EXIT
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mountpoint" "$dmg"
codesign --verify --deep --strict "$mountpoint/QuanPaste.app"
diff -qr "$app" "$mountpoint/QuanPaste.app"
[[ "$(readlink "$mountpoint/Applications")" == /Applications ]]
cleanup
trap - EXIT
QUANPASTE_VERIFY_HANDOFF=1 swift test \
  --filter IntegrationTests.testCompositeTransferAndExpiry
"$bin" --help >/dev/null
if "$bin" --test >/dev/null 2>&1; then exit 1; fi
if "$bin" --verify-ui >/dev/null 2>&1; then exit 1; fi
verify_bin="$(cat build/last-verify)/QuanVerify.app/Contents/MacOS/QuanVerify"
"$verify_bin" --test
"$verify_bin" --verify-workflow
"$verify_bin" --verify-ui --measure --idle-minute
