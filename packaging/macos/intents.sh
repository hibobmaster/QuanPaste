#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
output="$1"
bin="$2"
work=$(mktemp -d "$PWD/build/intent.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
printf '%s\n' "$PWD"/native/macos/Sources/QuanPaste/*.swift >"$work/sources"
const="$PWD/native/macos/.build/out/Intermediates.noindex/QuanPaste.build/Release/QuanPaste-p.build/Objects-normal/arm64/QuanPaste-primary.swiftconstvalues"
if [[ ! -s "$const" || "$const" -ot native/macos/Sources/QuanPaste/Intents.swift ]]; then
  # Legacy SwiftPM does not request constant extraction when compiling an executable.
  const="$work/intents.swiftconstvalues"
  printf '%s\n' '["AppIntent","AppShortcutsProvider"]' >"$work/protocols.json"
  xcrun swiftc -c -o "$work/Intents.o" -module-name QuanPaste -target arm64-apple-macosx14.0 \
    -F shared/build/bin/macosArm64/releaseFramework -I "$bin" -I "$bin/Modules" \
    -Xcc "-fmodule-map-file=$PWD/native/macos/Sources/CWebP/module.modulemap" \
    -const-gather-protocols-list "$work/protocols.json" -emit-const-values-path "$const" \
    native/macos/Sources/QuanPaste/Intents.swift
fi
printf '%s\n' "$const" >"$work/constants"
xcrun appintentsmetadataprocessor --output "$output" --module-name QuanPaste \
  --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" \
  --sdk-root "$(xcrun --show-sdk-path)" --xcode-version "$(xcodebuild -version | awk '/Build version/{print $3}')" \
  --platform-family macOS --deployment-target 14.0 --target-triple arm64-apple-macosx14.0 \
  --source-file-list "$work/sources" --swift-const-vals-list "$work/constants"
for intent in CaptureIntent ColorIntent PinImageIntent TextIntent; do
  grep -q "$intent" "$output/Metadata.appintents/extract.actionsdata"
done
