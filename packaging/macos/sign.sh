#!/bin/bash
set -euo pipefail
app="$1"
: "${SIGN_IDENTITY:?Missing signing identity}"
timestamp=--timestamp
if [[ "$SIGN_IDENTITY" == "Apple Development: "* ]]; then timestamp=--timestamp=none; fi
sign() { codesign --force "$timestamp" --options runtime --sign "$SIGN_IDENTITY" "$@"; }
while IFS= read -r -d '' path; do
  if [[ $(file -b "$path") == *Mach-O* ]]; then sign "$path"; fi
done < <(find "$app/Contents" -type f -print0)
while IFS= read -r -d '' bundle; do
  sign "$bundle"
done < <(find "$app/Contents/Resources" -maxdepth 1 -name '*.bundle' -print0)
sign "$app"
codesign --verify --deep --strict "$app"
