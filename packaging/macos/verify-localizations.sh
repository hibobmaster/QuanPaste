#!/bin/bash
# Run after swift test. A separate process is required for each preferred language.
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=packaging/macos/localizations.sh
source packaging/macos/localizations.sh
bin=$(swift build --show-bin-path)
bundle="$bin/QuanTests.xctest"
if [[ ! -d "$bundle" ]]; then bundle="$bin/QuanPastePackageTests.xctest"; fi
test -d "$bundle"
for language in "${quan_languages[@]}"; do
  export QUANPASTE_EXPECT_LANGUAGE="$language"
  for suite in VisualTests SettingsTests; do
    xcrun xctest -AppleLanguages "($language)" -XCTest "QuanTests.$suite" "$bundle"
  done
done
