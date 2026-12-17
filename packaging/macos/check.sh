#!/bin/bash
set -euo pipefail
# shellcheck source=packaging/macos/version.sh
source "$(dirname "$0")/version.sh"
# shellcheck source=packaging/macos/localizations.sh
source packaging/macos/localizations.sh
require_arm64
validate_bundle_id
for path in "$@"; do
  test -e "$path"
  bytes=$(find "$path" -type f -exec stat -f '%z' {} + | awk '{sum+=$1} END{printf "%.0f",sum}')
  echo "$path: $bytes bytes"
  [[ $bytes -gt 0 && $bytes -le 30000000 ]] || exit 1
  if [[ -d "$path" ]]; then
    bin="$path/Contents/MacOS/QuanPaste"
    info="$path/Contents/Info.plist"
    [[ $(plutil -extract CFBundleShortVersionString raw "$info") == "$QUANPASTE_VERSION" ]]
    [[ $(plutil -extract CFBundleVersion raw "$info") == "$QUANPASTE_BUILD" ]]
    [[ $(plutil -extract LSMinimumSystemVersion raw "$info") == 14.0 ]]
    [[ $(plutil -extract CFBundleIdentifier raw "$info") == "$QUANPASTE_BUNDLE_ID" ]]
    [[ $(plutil -extract LSApplicationCategoryType raw "$info") == "public.app-category.utilities" ]]
    [[ $(plutil -extract ITSAppUsesNonExemptEncryption raw "$info") == false ]]
    for notice in LICENSE WebP-LICENSE THIRD_PARTY_NOTICES.md PrivacyInfo.xcprivacy; do
      test -s "$path/Contents/Resources/$notice"
    done
    privacy="$path/Contents/Resources/PrivacyInfo.xcprivacy"
    plutil -lint "$privacy" >/dev/null
    [[ $(plutil -extract NSPrivacyTracking raw "$privacy") == false ]]
    grep -q 'NSPrivacyAccessedAPICategoryUserDefaults' "$privacy"
    grep -q 'CA92.1' "$privacy"
    grep -q 'NSPrivacyAccessedAPICategoryFileTimestamp' "$privacy"
    grep -q 'C617.1' "$privacy"
    for intent in CaptureIntent ColorIntent PinImageIntent TextIntent; do
      grep -q "$intent" "$path/Contents/Resources/Metadata.appintents/extract.actionsdata"
    done
    for lproj in packaging/macos/*.lproj; do
      [[ -d "$lproj" ]] || continue
      strings="$path/Contents/Resources/${lproj##*/}/Localizable.strings"
      for key in "Capture with QuanPaste" "Pin an image with QuanPaste" "Pick a color with QuanPaste" "Recognize text with QuanPaste" "Image"; do
        [[ -n $(plutil -extract "$key" raw "$strings") ]]
      done
    done
    res_bundle="$path/Contents/Resources/QuanPaste_Quan.bundle"
    test -d "$res_bundle"
    [[ $(plutil -extract CFBundleLocalizations raw -expect array "$info") == "${#quan_languages[@]}" ]]
    for i in "${!quan_languages[@]}"; do
      lang=${quan_languages[$i]}
      [[ $(plutil -extract "CFBundleLocalizations.$i" raw "$info") == "$lang" ]]
      test -s "$res_bundle/$lang.lproj/Localizable.strings" || test -s "$res_bundle/Contents/Resources/$lang.lproj/Localizable.strings"
    done
    [[ $(lipo -archs "$bin") == arm64 ]]
    [[ $(xcrun vtool -show-build "$bin" | awk '/minos/ {print $2}') == 14.0 ]]
    [[ -z $(find "$path" -iname '*.dylib' -print) ]]
    otool -L "$bin" >build/linked-libraries.txt
    if tail -n +2 build/linked-libraries.txt | grep -Ev '^[[:space:]]+(/System/|/usr/lib/|@rpath/libswift)';then exit 1;fi
  fi
done
