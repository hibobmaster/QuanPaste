#!/bin/bash
# Xcode build phase for the already compiled SwiftPM app.
set -eu
src="$SRCROOT/staged.app/Contents"
dest="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH"
mkdir -p "$dest/MacOS"
ditto "$src/MacOS/QuanPaste" "$dest/MacOS/QuanPaste"
codesign --remove-signature "$dest/MacOS/QuanPaste"
ditto "$src/Resources" "$dest/Resources"
# Xcode does not re-sign resource-only bundles at export. Leave these strings
# sealed by the enclosing app, without a separate staging or development signature.
bundle="$dest/Resources/QuanPaste_Quan.bundle"
if plutil -extract CFBundleExecutable raw "$bundle/Contents/Info.plist" >/dev/null 2>&1; then
  echo "Unexpected executable in the localization bundle." >&2
  exit 1
fi
codesign --remove-signature "$bundle"
if [[ -d "$bundle/Contents/_CodeSignature" ]]; then
  rmdir "$bundle/Contents/_CodeSignature"
fi
