#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/lcms2-${LITTLE_CMS2_VERSION}"
BUILD="$ROOT/build/lcms2-${LITTLE_CMS2_VERSION}"
PREFIX="$ROOT/output"
LOG="$ROOT/logs/lcms2-build.log"

mkdir -p "$BUILD" "$PREFIX" "$ROOT/logs"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

export CFLAGS="-arch arm64 -isysroot $SDKROOT"
export CXXFLAGS="$CFLAGS"
export LDFLAGS="-arch arm64 -isysroot $SDKROOT"

unset CPPFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
unset LIBRARY_PATH

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

cd "$BUILD"

{
    echo "===== Little CMS ${LITTLE_CMS2_VERSION} ====="

    "$SRC/configure" \
        --prefix="$PREFIX" \
        --enable-static \
        --disable-shared \
        --without-jpeg \
        --without-tiff

    make -j"$(sysctl -n hw.logicalcpu)"
    make install

    echo "===== Build Complete ====="

} 2>&1 | tee "$LOG"
