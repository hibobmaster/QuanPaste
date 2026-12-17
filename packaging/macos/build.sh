#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=packaging/macos/version.sh
source packaging/macos/version.sh
# shellcheck source=packaging/macos/localizations.sh
source packaging/macos/localizations.sh
require_arm64
validate_bundle_id
mode=${1:-development}
case "$mode" in
  development|local|release|sandbox|appstore) ;;
  *) echo "Usage: $0 [development|local|release|sandbox|appstore]" >&2; exit 2 ;;
esac
if [[ "$mode" == sandbox ]]; then
  export QUANPASTE_BUNDLE_ID="${QUANPASTE_BUNDLE_ID}.sandbox"
fi
mkdir -p build
bash packaging/macos/webp.sh
# The vision job runs these two suites from this same test bundle on macOS 26.
if [[ "${QUANPASTE_SPLIT_VISION_TESTS:-}" == 1 ]]; then
  swift test --skip '^QuanTests\.(RecognitionTests|IndexTests)/'
else
  swift test
fi
release_flags=(-c release -Xswiftc -Osize -Xlinker -dead_strip)
if [[ "$mode" == sandbox ]]; then
  release_flags+=(-Xswiftc -DQUAN_SANDBOX -Xswiftc -DQUAN_SANDBOX_TEST)
elif [[ "$mode" == appstore ]]; then
  release_flags+=(-Xswiftc -DQUAN_SANDBOX)
fi
swift build "${release_flags[@]}" --product QuanPaste
if [[ "$mode" == development ]]; then
  swift build "${release_flags[@]}" --product QuanVerify
fi
bin=$(swift build -c release --show-bin-path)
prefix=dist
if [[ "$mode" == development ]]; then prefix=dev; fi
dest=$(mktemp -d "$PWD/build/$prefix.XXXXXXXX")
app="$dest/QuanPaste.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp "$bin/QuanPaste" "$app/Contents/MacOS/"
strip -x "$app/Contents/MacOS/QuanPaste"
cp -R "$bin/QuanPaste_Quan.bundle" "$app/Contents/Resources/"
cp build/libs/WebP-LICENSE LICENSE THIRD_PARTY_NOTICES.md packaging/macos/PrivacyInfo.xcprivacy "$app/Contents/Resources/"
cat >"$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>QuanPaste</string>
<key>CFBundleIdentifier</key><string>$QUANPASTE_BUNDLE_ID</string>
<key>CFBundleName</key><string>QuanPaste</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$QUANPASTE_BUILD</string>
<key>CFBundleShortVersionString</key><string>$QUANPASTE_VERSION</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array/>
<key>ITSAppUsesNonExemptEncryption</key><false/>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
if [[ -n "${QUANPASTE_WEBSITE_URL:-}" ]]; then
  plutil -replace QPWebsiteURL -string "$QUANPASTE_WEBSITE_URL" "$app/Contents/Info.plist"
fi
if [[ -n "${QUANPASTE_PRIVACY_URL:-}" ]]; then
  plutil -replace QPPrivacyPolicyURL -string "$QUANPASTE_PRIVACY_URL" "$app/Contents/Info.plist"
fi
if [[ -n "${QUANPASTE_SUPPORT_URL:-}" ]]; then
  plutil -replace QPSupportURL -string "$QUANPASTE_SUPPORT_URL" "$app/Contents/Info.plist"
fi
for i in "${!quan_languages[@]}"; do
  plutil -insert "CFBundleLocalizations.$i" -string "${quan_languages[$i]}" "$app/Contents/Info.plist"
done
bash packaging/macos/intents.sh "$app/Contents/Resources" "$bin"
for lproj in packaging/macos/*.lproj; do
  [[ -d "$lproj" ]] || continue
  target="$app/Contents/Resources/${lproj##*/}"
  mkdir -p "$target"
  plutil -convert binary1 -o "$target/Localizable.strings" "$lproj/Localizable.strings"
done
bash packaging/macos/icons.sh "$app"
bash packaging/macos/check.sh "$app"
if [[ "$mode" == development ]]; then
  dest_verify=$(mktemp -d "$PWD/build/verify.XXXXXXXX")
  verify_app="$dest_verify/QuanVerify.app"
  mkdir -p "$verify_app/Contents/"{MacOS,Resources}
  cp "$bin/QuanVerify" "$verify_app/Contents/MacOS/"
  strip -x "$verify_app/Contents/MacOS/QuanVerify"
  cp -R "$bin/QuanPaste_Quan.bundle" "$verify_app/Contents/Resources/"
  cat >"$verify_app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>QuanVerify</string>
<key>CFBundleIdentifier</key><string>${QUANPASTE_BUNDLE_ID}.verify</string>
<key>CFBundleName</key><string>QuanVerify</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$QUANPASTE_BUILD</string>
<key>CFBundleShortVersionString</key><string>$QUANPASTE_VERSION</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
  exec bash packaging/macos/development.sh "$dest" "$dest_verify"
fi
if [[ "$mode" == sandbox ]]; then
  identity=${SIGN_IDENTITY:-"Apple Development"}
  codesign --force --sign "$identity" "$app/Contents/Resources/QuanPaste_Quan.bundle"
  codesign --force --options runtime --sign "$identity" --entitlements packaging/macos/Sandbox.entitlements "$app"
  codesign --verify --deep --strict "$app"
  "$app/Contents/MacOS/QuanPaste" --sandbox-check
  echo "$dest" >build/last-sandbox
  echo "$app"
  exit 0
fi
codesign --force --sign - "$app/Contents/Resources/QuanPaste_Quan.bundle"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
"$app/Contents/MacOS/QuanPaste" --help >/dev/null
if "$app/Contents/MacOS/QuanPaste" --test >/dev/null 2>&1; then exit 1; fi
if "$app/Contents/MacOS/QuanPaste" --verify-ui >/dev/null 2>&1; then exit 1; fi
if "$app/Contents/MacOS/QuanPaste" --sandbox-check >/dev/null 2>&1; then exit 1; fi
echo "$dest" >build/last-dist
case "$mode" in
release) ln -s /Applications "$dest/Applications"; bash packaging/macos/release.sh "$dest" ;;
appstore) bash packaging/macos/appstore.sh "$dest" ;;
local)
  ln -s /Applications "$dest/Applications"
  dmg="build/QuanPaste-$QUANPASTE_VERSION-local.dmg"
  hdiutil create -ov -volname QuanPaste -srcfolder "$dest" -format UDZO "$dmg"
  bash packaging/macos/check.sh "$app" "$dmg"
  hdiutil verify "$dmg"
  bash packaging/macos/checksum.sh "$dmg" ;;
*) exit 2 ;;
esac
