#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
# Preserve the previous development app's signing identity across rebuilds.
previous=
if [[ -s build/last-dev ]]; then
  previous="$(cat build/last-dev)/QuanPaste.app"
fi
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
  if [[ -d "$previous" ]]; then
    SIGN_IDENTITY=$(codesign -dv --verbose=2 "$previous" 2>&1 | sed -n 's/^Authority=\(Apple Development: .*\)$/\1/p')
  else
    SIGN_IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/"Apple Development: / {print $2}')
  fi
fi
if [[ "$SIGN_IDENTITY" != "Apple Development: "* || "$SIGN_IDENTITY" == *$'\n'* ]]; then
  echo "Set SIGN_IDENTITY to one Apple Development identity. No ad hoc fallback." >&2
  exit 1
fi
export SIGN_IDENTITY
if [[ -n "${1:-}" ]]; then
  dest=$1
else
  dest=$(mktemp -d "$PWD/build/dev.XXXXXXXX")
  ditto "$(cat build/last-dist)/QuanPaste.app" "$dest/QuanPaste.app"
fi
verify_dest=${2:-}
app="$dest/QuanPaste.app"
bash packaging/macos/sign.sh "$app"
if [[ -d "$previous" ]]; then
  requirement() { codesign -dr- "$1" 2>&1 | sed -n 's/^designated => //p'; }
  old=$(requirement "$previous")
  if [[ -z "$old" || "$old" != "$(requirement "$app")" ]]; then
    echo "Development signing requirement changed. Keeping the previous test app." >&2
    exit 1
  fi
fi
"$app/Contents/MacOS/QuanPaste" --help >/dev/null
if "$app/Contents/MacOS/QuanPaste" --test >/dev/null 2>&1; then exit 1; fi
if "$app/Contents/MacOS/QuanPaste" --verify-ui >/dev/null 2>&1; then exit 1; fi
if [[ -n "$verify_dest" && -d "$verify_dest/QuanVerify.app" ]]; then
  bash packaging/macos/sign.sh "$verify_dest/QuanVerify.app"
  "$verify_dest/QuanVerify.app/Contents/MacOS/QuanVerify" --test
  echo "$verify_dest" >build/last-verify
fi
ln -s /Applications "$dest/Applications"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
dmg="build/QuanPaste-$version-development.dmg"
hdiutil create -ov -volname QuanPaste -srcfolder "$dest" -format UDZO "$dmg"
codesign --sign "$SIGN_IDENTITY" --timestamp=none "$dmg"
codesign --verify --strict "$dmg"
hdiutil verify "$dmg"
bash packaging/macos/check.sh "$app" "$dmg"
bash packaging/macos/checksum.sh "$dmg"
echo "$dest" >build/last-dev
echo "Development app: $app"
