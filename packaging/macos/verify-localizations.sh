#!/bin/bash
# Run after swift test. A separate process is required for each preferred language.
set -euo pipefail
cd "$(dirname "$0")/../.."
bin=$(swift build --package-path native/macos --show-bin-path)
bundle="$bin/QuanTests.xctest"
if [[ ! -d "$bundle" ]]; then bundle="$bin/QuanPastePackageTests.xctest"; fi
test -d "$bundle"
for language in zh-Hans zh-Hant en; do
  export QUANPASTE_EXPECT_LANGUAGE="$language"
  for suite in VisualTests SettingsTests; do
    xcrun xctest -AppleLanguages "($language)" -XCTest "QuanTests.$suite" "$bundle"
  done
done
