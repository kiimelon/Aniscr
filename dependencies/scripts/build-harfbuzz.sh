#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/harfbuzz-${HARFBUZZ_VERSION}"
BUILD="$ROOT/build/harfbuzz-${HARFBUZZ_VERSION}"
PREFIX="$ROOT/output"
LOG="$ROOT/logs/harfbuzz-build.log"

mkdir -p "$BUILD" "$PREFIX" "$ROOT/logs"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

export CFLAGS="-arch arm64 -mcpu=$ANISCR_CPU_BASELINE -isysroot $SDKROOT"
export CXXFLAGS="$CFLAGS"
export LDFLAGS="-arch arm64 -mcpu=$ANISCR_CPU_BASELINE -isysroot $SDKROOT"

unset CPPFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
unset LIBRARY_PATH

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

{
    echo "===== HarfBuzz ${HARFBUZZ_VERSION} ====="

    meson setup "$BUILD" "$SRC" \
        --prefix="$PREFIX" \
        --libdir=lib \
        --default-library=static \
        --buildtype=release \
        --wrap-mode=nofallback \
        -Dprefer_static=true \
        -Dauto_features=disabled \
        -Dfreetype=enabled \
        -Dcoretext=enabled \
        -Dzlib=enabled \
        -Draster=enabled \
        -Dvector=enabled \
        -Dgpu=enabled \
        -Dsubset=enabled \
        -Dgpu_demo=disabled \
        -Dtests=disabled \
        -Dutilities=disabled \
        -Ddocs=disabled \
        -Dintrospection=disabled

    echo "===== Building ====="
    meson compile -C "$BUILD"

    echo "===== Installing ====="
    meson install -C "$BUILD"

    echo "===== Build Complete ====="

} 2>&1 | tee "$LOG"
