#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/fribidi-${FRIBIDI_VERSION}"
BUILD="$ROOT/build/fribidi-${FRIBIDI_VERSION}"
PREFIX="$ROOT/output"
LOG="$ROOT/logs/fribidi-build.log"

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

{
    echo "===== FriBidi ${FRIBIDI_VERSION} ====="

    meson setup "$BUILD" "$SRC" \
        --prefix="$PREFIX" \
        --libdir=lib \
        --default-library=static \
        --buildtype=release \
        --wrap-mode=nofallback \
        -Ddeprecated=true \
        -Ddocs=false \
        -Dbin=false \
        -Dtests=false

    echo "===== Building ====="

    meson compile -C "$BUILD"

    echo "===== Installing ====="

    meson install -C "$BUILD"

    echo "===== Build Complete ====="

} 2>&1 | tee "$LOG"
