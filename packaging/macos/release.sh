#!/bin/bash
set -euo pipefail
# shellcheck source=packaging/macos/version.sh
source "$(dirname "$0")/version.sh"
require_arm64
: "${SIGN_IDENTITY:?Set Developer ID Application identity}"
: "${NOTARY_PROFILE:?Set notarytool keychain profile name}"
[[ "$SIGN_IDENTITY" == "Developer ID Application: "* ]]
security find-identity -v -p codesigning | grep -F "$SIGN_IDENTITY"
app="$1/QuanPaste.app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
dmg="build/QuanPaste-$version-macos-arm64.dmg"
bash packaging/macos/sign.sh "$app"
"$app/Contents/MacOS/QuanPaste" --help >/dev/null
if "$app/Contents/MacOS/QuanPaste" --test >/dev/null 2>&1; then exit 1; fi
if "$app/Contents/MacOS/QuanPaste" --verify-ui >/dev/null 2>&1; then exit 1; fi
hdiutil create -ov -volname QuanPaste -srcfolder "$1" -format UDZO "$dmg"
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$dmg"
notary_args=(--keychain-profile "$NOTARY_PROFILE")
if [[ -n "${NOTARY_KEYCHAIN:-}" ]]; then
  notary_args+=(--keychain "$NOTARY_KEYCHAIN")
fi
xcrun notarytool submit "$dmg" "${notary_args[@]}" --wait --output-format json >build/notary.json
test "$(plutil -extract status raw build/notary.json)" = Accepted
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
spctl --assess --type open --context context:primary-signature -v "$dmg"
spctl --assess --type execute -v "$app"
bash packaging/macos/check.sh "$app" "$dmg"
bash packaging/macos/checksum.sh "$dmg"
