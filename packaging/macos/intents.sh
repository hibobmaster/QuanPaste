#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=packaging/macos/version.sh
source packaging/macos/version.sh
require_arm64
output="$1"
bin="$2"
work=$(mktemp -d "$PWD/build/intent.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
printf '%s\n' "$PWD"/Sources/QuanPaste/*.swift >"$work/sources"
const="$PWD/.build/out/Intermediates.noindex/QuanPaste.build/Release/QuanPaste-p.build/Objects-normal/arm64/QuanPaste-primary.swiftconstvalues"
if [[ ! -s "$const" || "$const" -ot Sources/QuanPaste/Intents.swift ]]; then
  # Legacy SwiftPM does not request constant extraction when compiling an executable.
  const="$work/intents.swiftconstvalues"
  printf '%s\n' '["AppIntent","AppShortcutsProvider"]' >"$work/protocols.json"
  xcrun swiftc -c -swift-version 6 -o "$work/Intents.o" -module-name QuanPaste -target arm64-apple-macosx14.0 \
    -I "$bin" -I "$bin/Modules" \
    -Xcc "-fmodule-map-file=$PWD/build/webp/CWebP.xcframework/macos-arm64/Headers/module.modulemap" \
    -const-gather-protocols-list "$work/protocols.json" -emit-const-values-path "$const" \
    Sources/QuanPaste/Intents.swift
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
# The system sends Stop to conforming actions only. Check the packaged
# descriptors as well as invoking the Swift handlers in --verify-workflow.
if xcrun --sdk macosx --show-sdk-version | awk -F. '{ exit !($1 > 26 || ($1 == 26 && $2 >= 4)) }'; then
  for intent in CaptureIntent ColorIntent TextIntent; do
    plutil -extract "actions.$intent.systemProtocols" json -o - \
      "$output/Metadata.appintents/extract.actionsdata" | grep -F 'com.apple.link.systemProtocol.Cancellable' >/dev/null
  done
fi
