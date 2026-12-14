#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
export SIGN_IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development: / { print $2; exit }')}"
[[ "$SIGN_IDENTITY" == "Apple Development: "* ]]
dest=$(mktemp -d "$PWD/build/dev.XXXXXXXX")
echo "$dest" >build/last-dev
app="$dest/QuanPaste.app"
ditto "$(cat build/last-dist)/QuanPaste.app" "$app"
bash packaging/macos/sign.sh "$app"
"$app/Contents/MacOS/QuanPaste" --test
ln -s /Applications "$dest/Applications"
dmg=build/QuanPaste-0.2.0-development.dmg
hdiutil create -ov -volname QuanPaste -srcfolder "$dest" -format UDZO "$dmg"
codesign --sign "$SIGN_IDENTITY" --timestamp=none "$dmg"
codesign --verify --strict "$dmg"
hdiutil verify "$dmg"
bash packaging/macos/check.sh "$app" "$dmg"
shasum -a 256 "$dmg" >"$dmg.sha256"
