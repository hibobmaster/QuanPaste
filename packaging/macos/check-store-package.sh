#!/bin/bash
# Verify the exported payload, including the resource bundle that Xcode leaves
# untouched when replacing the app's development signature at distribution.
set -euo pipefail
pkg=${1:?Expected exported Mac App Store installer}
work=$(mktemp -d "$PWD/build/check-store.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
pkgutil --expand-full "$pkg" "$work/expanded"
app=$(find "$work/expanded" -path '*/Payload/QuanPaste.app' -type d)
test -d "$app"
codesign --verify --deep --strict "$app"
bash packaging/macos/check.sh "$app"
bundle="$app/Contents/Resources/QuanPaste_Quan.bundle"
if [[ -f "$bundle/Contents/_CodeSignature/CodeSignature" ]] || codesign -d "$bundle" 2>/dev/null; then
  echo "Unexpected separate signature on the localization bundle (ITMS-90284)." >&2
  exit 1
fi
while IFS= read -r -d '' resource; do
  if [[ $(file -b "$resource") == *Mach-O* ]]; then
    echo "Unexpected Mach-O file in the localization bundle." >&2
    exit 1
  fi
  relative=${resource#"$app/Contents/"}
  /usr/libexec/PlistBuddy -c "Print :files2:$relative" "$app/Contents/_CodeSignature/CodeResources" >/dev/null
done < <(find "$bundle" -type f -print0)
