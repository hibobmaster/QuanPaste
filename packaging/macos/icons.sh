#!/bin/bash
# Compile the layered icon before signing. Keep the legacy ICNS for older macOS.
set -euo pipefail
app=${1:?Expected app bundle}
out=$(mktemp -d "$PWD/build/icons.XXXXXXXX")
trap 'rm -r "$out"' EXIT
xcrun actool "$PWD/design/icons/QuanPaste.icon" --compile "$out" --platform macosx \
  --minimum-deployment-target 14.0 --app-icon QuanPaste \
  --output-partial-info-plist "$out/info.plist" --output-format human-readable-text
for resource in Assets.car QuanPaste.icns; do
  test -s "$out/$resource"
  cp "$out/$resource" "$app/Contents/Resources/"
done
for key in CFBundleIconName CFBundleIconFile; do
  value=$(plutil -extract "$key" raw "$out/info.plist")
  plutil -replace "$key" -string "$value" "$app/Contents/Info.plist"
done
