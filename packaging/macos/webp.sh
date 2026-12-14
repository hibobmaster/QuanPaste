#!/bin/bash
set -euo pipefail
mkdir -p build/webp build/libs
cd build/webp
if ! test -f libwebp.tar.gz; then
  curl -fsSL --retry 3 https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-1.6.0.tar.gz -o download.tmp
  mv download.tmp libwebp.tar.gz
fi
echo 'e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564  libwebp.tar.gz' | shasum -a 256 -c -
export MACOSX_DEPLOYMENT_TARGET=14.0
if ! test -f libwebp-1.6.0/src/.libs/libwebp.a; then
  tar xzf libwebp.tar.gz
  (cd libwebp-1.6.0 && ./configure --disable-shared --enable-static --disable-gl --disable-sdl --disable-png --disable-jpeg --disable-tiff --disable-gif && make -j4 -C sharpyuv && make -j4 -C src)
fi
cp libwebp-1.6.0/COPYING ../libs/WebP-LICENSE
