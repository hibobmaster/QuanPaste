#!/bin/bash
# Use Xcode automatic signing without rebuilding the SwiftPM executable.
set -euo pipefail
# shellcheck source=packaging/macos/version.sh
source "$(dirname "$0")/version.sh"
team=${MAS_TEAM_ID:?Set MAS_TEAM_ID to your Apple Developer team ID}
[[ "$team" =~ ^[A-Z0-9]{10}$ ]] || { echo "Invalid MAS_TEAM_ID" >&2; exit 1; }
app=${1:?Expected staged QuanPaste.app}
bash packaging/macos/check.sh "$app"
work=$(mktemp -d "$PWD/build/store.XXXXXXXX")
project="$work/QuanPaste.xcodeproj"
archive="$work/QuanPaste.xcarchive"
mkdir "$project"
cp packaging/macos/Store.pbxproj "$project/project.pbxproj"
cp packaging/macos/stage-store.sh "$work/stage.sh"
ditto "$app" "$work/staged.app"
cp packaging/macos/Sandbox.entitlements "$work/App.entitlements"
# These placeholders are expanded by Xcode during code signing.
# shellcheck disable=SC2016
plutil -replace 'com\.apple\.application-identifier' -string '$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)' "$work/App.entitlements"
plutil -replace 'com\.apple\.developer\.team-identifier' -string "$team" "$work/App.entitlements"

xcodebuild -quiet -project "$project" -scheme QuanPaste -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$archive" -derivedDataPath "$work/DerivedData" \
  -allowProvisioningUpdates DEVELOPMENT_TEAM="$team" PRODUCT_BUNDLE_IDENTIFIER="$QUANPASTE_BUNDLE_ID" \
  MARKETING_VERSION="$QUANPASTE_VERSION" CURRENT_PROJECT_VERSION="$QUANPASTE_BUILD" archive
archived="$archive/Products/Applications/QuanPaste.app"
codesign --verify --deep --strict "$archived"
bash packaging/macos/check.sh "$archived"
symbols="$(swift build -c release --show-bin-path)/QuanPaste.dSYM"
uuid() { xcrun dwarfdump --uuid "$1" | awk '/arm64/ {print $2}'; }
id=$(uuid "$archived/Contents/MacOS/QuanPaste")
[[ -n "$id" && "$id" == "$(uuid "$symbols")" && "$id" == "$(uuid "$app/Contents/MacOS/QuanPaste")" ]] || {
  echo "Archived executable and debug symbols must match the staged build." >&2
  exit 1
}
ditto "$symbols" "$archive/dSYMs/QuanPaste.app.dSYM"

# Upload is a separate, explicit step. Keep the version from version.sh.
for destination in export upload; do
  options="$work/$destination.plist"
  plutil -create xml1 "$options"
  plutil -insert method -string app-store-connect "$options"
  plutil -insert destination -string "$destination" "$options"
  plutil -insert teamID -string "$team" "$options"
  plutil -insert signingStyle -string automatic "$options"
  plutil -insert manageAppVersionAndBuildNumber -bool NO "$options"
  plutil -insert uploadSymbols -bool YES "$options"
done
xcodebuild -exportArchive -allowProvisioningUpdates -archivePath "$archive" \
  -exportOptionsPlist "$work/export.plist" -exportPath "$work/export"
pkg="$work/export/QuanPaste.pkg"
pkgutil --check-signature "$pkg"
bash packaging/macos/check.sh "$pkg"
bash packaging/macos/check-store-package.sh "$pkg"
summary="$work/export/DistributionSummary.plist"
[[ $(plutil -extract 'QuanPaste\.pkg.0.entitlements.com\.apple\.application-identifier' raw "$summary") == "$team.$QUANPASTE_BUNDLE_ID" ]]
[[ $(plutil -extract 'QuanPaste\.pkg.0.entitlements.com\.apple\.security\.app-sandbox' raw "$summary") == true ]]
output="build/QuanPaste-$QUANPASTE_VERSION-mas.pkg"
cp "$pkg" "$output"
bash packaging/macos/checksum.sh "$output"
echo "$work" >build/last-store
echo "$archive"
echo "$output"
