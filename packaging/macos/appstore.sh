#!/bin/bash
set -euo pipefail
# shellcheck source=packaging/macos/version.sh
source "$(dirname "$0")/version.sh"
require_arm64
validate_bundle_id

app_dir=${1:?Expected staging directory containing QuanPaste.app}
app="$app_dir/QuanPaste.app"
test -d "$app"

if [[ -n "${MAS_TEAM_ID:-}" ]]; then
  exec bash packaging/macos/archive-store.sh "$app"
fi

app_identity=${MAS_APP_IDENTITY:-${SIGN_IDENTITY:-}}
installer_identity=${MAS_INSTALLER_IDENTITY:-}
profile=${MAS_PROVISIONING_PROFILE:-}

: "${app_identity:?Set MAS_APP_IDENTITY (e.g. 'Apple Distribution: ...' or '3rd Party Mac Developer Application: ...')}"
: "${installer_identity:?Set MAS_INSTALLER_IDENTITY (e.g. '3rd Party Mac Developer Installer: ...')}"
: "${profile:?Set MAS_PROVISIONING_PROFILE to the Mac App Store .provisionprofile path}"
test -s "$profile"

security find-identity -v -p codesigning | grep -F "$app_identity" >/dev/null

work=$(mktemp -d "$PWD/build/mas.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

security cms -D -i "$profile" >"$work/profile.plist"
team_id=$(plutil -extract TeamIdentifier.0 raw "$work/profile.plist")
profile_app_id=$(plutil -extract 'Entitlements.com\.apple\.application-identifier' raw "$work/profile.plist")
expected_app_id="${team_id}.${QUANPASTE_BUNDLE_ID}"
if [[ "$profile_app_id" != "$expected_app_id" && "$profile_app_id" != "${team_id}.*" ]]; then
  echo "Error: Provisioning profile application-identifier '$profile_app_id' does not match '$expected_app_id'." >&2
  exit 1
fi

cp "$profile" "$app/Contents/embedded.provisionprofile"
cp packaging/macos/Sandbox.entitlements "$work/AppStore.entitlements"
plutil -replace 'com\.apple\.application-identifier' -string "$expected_app_id" "$work/AppStore.entitlements"
plutil -replace 'com\.apple\.developer\.team-identifier' -string "$team_id" "$work/AppStore.entitlements"

sign_inner() {
  codesign --force --timestamp --sign "$app_identity" "$@"
}

while IFS= read -r -d '' path; do
  if [[ "$path" == "$app/Contents/MacOS/QuanPaste" ]]; then continue; fi
  if [[ $(file -b "$path") == *Mach-O* ]]; then sign_inner "$path"; fi
done < <(find "$app/Contents" -type f -print0)

while IFS= read -r -d '' bundle; do
  sign_inner "$bundle"
done < <(find "$app/Contents/Resources" -maxdepth 1 -name '*.bundle' -print0)

codesign --force --timestamp --sign "$app_identity" \
  --entitlements "$work/AppStore.entitlements" "$app"
codesign --verify --deep --strict "$app"

bash packaging/macos/check.sh "$app"

version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
pkg="build/QuanPaste-$version-mas.pkg"
productbuild --component "$app" /Applications --sign "$installer_identity" "$pkg"
pkgutil --check-signature "$pkg"
bash packaging/macos/check.sh "$pkg"
bash packaging/macos/checksum.sh "$pkg"
echo "$pkg"
