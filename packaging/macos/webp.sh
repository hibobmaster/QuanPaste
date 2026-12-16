#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=packaging/macos/version.sh
source packaging/macos/version.sh
require_arm64

mkdir -p build/webp build/libs
stamp="$LIBWEBP_VERSION-$LIBWEBP_SHA256"
if [[ -d build/webp/CWebP.xcframework ]] \
  && [[ -f build/webp/.xcframework-version ]] \
  && [[ "$(cat build/webp/.xcframework-version)" == "$stamp" ]] \
  && [[ -s build/libs/WebP-LICENSE ]]; then
  exit 0
fi

jobs=$(sysctl -n hw.ncpu 2>/dev/null || echo 4)
if [[ ! "$jobs" =~ ^[0-9]+$ || "$jobs" -lt 1 ]]; then
  jobs=4
fi

cd build/webp
src_dir="libwebp-$LIBWEBP_VERSION"
tarball="libwebp-$LIBWEBP_VERSION.tar.gz"

if [[ ! -f "$src_dir/src/.libs/libwebp.a" || ! -f "$src_dir/sharpyuv/.libs/libsharpyuv.a" ]]; then
  if [[ ! -f "$tarball" ]]; then
    curl -fsSL --retry 3 \
      "https://storage.googleapis.com/downloads.webmproject.org/releases/webp/$tarball" \
      -o download.tmp
    mv download.tmp "$tarball"
  fi
  echo "$LIBWEBP_SHA256  $tarball" | shasum -a 256 -c -
  tar xzf "$tarball"
  export MACOSX_DEPLOYMENT_TARGET=14.0
  (
    cd "$src_dir"
    ./configure --disable-shared --enable-static \
      --disable-gl --disable-sdl --disable-png --disable-jpeg --disable-tiff --disable-gif
    make -j"$jobs" -C sharpyuv
    make -j"$jobs" -C src
  )
elif [[ -f "$tarball" ]]; then
  echo "$LIBWEBP_SHA256  $tarball" | shasum -a 256 -c -
fi

stage=$(mktemp -d "$PWD/stage.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT

libtool -static -o "$stage/libCWebP.a" \
  "$src_dir/src/.libs/libwebp.a" \
  "$src_dir/sharpyuv/.libs/libsharpyuv.a"

mkdir -p "$stage/Headers/webp"
cp "$src_dir/src/webp/"{encode.h,decode.h,types.h} "$stage/Headers/webp/"
cat >"$stage/Headers/module.modulemap" <<'EOF'
module CWebP [system] {
  header "webp/encode.h"
  header "webp/decode.h"
  export *
}
EOF

xcodebuild -create-xcframework \
  -library "$stage/libCWebP.a" \
  -headers "$stage/Headers" \
  -output "$stage/CWebP.xcframework" >/dev/null
rm -rf CWebP.xcframework
mv "$stage/CWebP.xcframework" CWebP.xcframework
printf '%s\n' "$stamp" >.xcframework-version

cp "$src_dir/COPYING" ../libs/WebP-LICENSE
