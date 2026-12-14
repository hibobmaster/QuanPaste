#!/bin/bash
set -euo pipefail
for path in "$@"; do
  test -e "$path"
  bytes=$(find "$path" -type f -exec stat -f '%z' {} + | awk '{sum+=$1} END{printf "%.0f",sum}')
  echo "$path: $bytes bytes"
  [[ $bytes -gt 0 && $bytes -le 30000000 ]] || exit 1
  if [[ -d "$path" ]]; then
    bin="$path/Contents/MacOS/QuanPaste"
    [[ $(lipo -archs "$bin") == arm64 ]]
    [[ -z $(find "$path" \( -iname '*.jar' -o -iname '*skiko*' -o -iname '*jvm*' -o -iname '*jdbc*' -o -iname runtime -o -iname '*.dylib' \) -print) ]]
    otool -L "$bin" >build/linked-libraries.txt
    if tail -n +2 build/linked-libraries.txt | grep -Ev '^[[:space:]]+(/System/|/usr/lib/|@rpath/libswift)';then exit 1;fi
  fi
done
