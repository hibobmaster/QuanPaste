#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
source packaging/macos/version.sh
mode=${1:-development}
case "$mode" in
  development|local|release) ;;
  *) echo "Usage: $0 [development|local|release]" >&2; exit 2 ;;
esac
mkdir -p build
"${GRADLE:-./gradlew}" :shared:linkReleaseFrameworkMacosArm64 :shared:macosArm64Test
bash packaging/macos/webp.sh
swift test --package-path native/macos
swift build --package-path native/macos -c release
bin=$(swift build --package-path native/macos -c release --show-bin-path)
prefix=dist
if [[ "$mode" == development ]]; then prefix=dev; fi
dest=$(mktemp -d "$PWD/build/$prefix.XXXXXXXX")
app="$dest/QuanPaste.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp "$bin/QuanPaste" "$app/Contents/MacOS/"
strip -x "$app/Contents/MacOS/QuanPaste"
cp build/libs/WebP-LICENSE LICENSE "$app/Contents/Resources/"
cat >"$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>QuanPaste</string>
<key>CFBundleIdentifier</key><string>com.bobmaster.quanpaste</string>
<key>CFBundleName</key><string>QuanPaste</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$QUANPASTE_BUILD</string>
<key>CFBundleShortVersionString</key><string>$QUANPASTE_VERSION</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string><string>zh-Hant</string></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
bash packaging/macos/intents.sh "$app/Contents/Resources" "$bin"
for lang in zh-Hans zh-Hant; do
  mkdir -p "$app/Contents/Resources/$lang.lproj"
  plutil -convert binary1 -o "$app/Contents/Resources/$lang.lproj/Localizable.strings" \
    "packaging/macos/$lang.lproj/Localizable.strings"
done
bash packaging/macos/icons.sh "$app"
bash packaging/macos/check.sh "$app"
if [[ "$mode" == development ]]; then
  exec bash packaging/macos/development.sh "$dest"
fi
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
"$app/Contents/MacOS/QuanPaste" --test
echo "$dest" >build/last-dist
case "$mode" in
release) ln -s /Applications "$dest/Applications"; bash packaging/macos/release.sh "$dest" ;;
local)
  ln -s /Applications "$dest/Applications"
  dmg="build/QuanPaste-$QUANPASTE_VERSION-local.dmg"
  hdiutil create -ov -volname QuanPaste -srcfolder "$dest" -format UDZO "$dmg"
  bash packaging/macos/check.sh "$app" "$dmg"
  hdiutil verify "$dmg"
  shasum -a 256 "$dmg" >"$dmg.sha256" ;;
*) exit 2 ;;
esac
