#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/dav1d-${DAV1D_VERSION}"
BUILD="$ROOT/build/dav1d-${DAV1D_VERSION}"
PREFIX="$ROOT/output"
ARCHIVE="$ROOT/local/dav1d-${DAV1D_VERSION}.tar.xz"
LOG="$ROOT/logs/dav1d-build.log"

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
    echo "===== dav1d ${DAV1D_VERSION} ====="

    echo "===== SOURCE INTEGRITY ====="

    ACTUAL="$(shasum -a 256 "$ARCHIVE" | awk '{print $1}')"

    test "$ACTUAL" = "$DAV1D_SHA256"

    echo "SHA256: PASS"

    echo "===== CONFIGURING ====="

    SETUP_ARGS=()

    if [ -f "$BUILD/meson-private/coredata.dat" ]; then
        SETUP_ARGS+=(--reconfigure)
    fi

    meson setup \
        ${SETUP_ARGS[@]+"${SETUP_ARGS[@]}"} \
        "$BUILD" "$SRC" \
        --prefix="$PREFIX" \
        --libdir=lib \
        --default-library=static \
        --buildtype=release \
        --wrap-mode=nofallback \
        -Dprefer_static=true \
        -Denable_asm=true \
        -Dbitdepths=8,16 \
        -Denable_tools=false \
        -Denable_examples=false \
        -Denable_tests=false \
        -Denable_docs=false

    echo "===== BUILDING ====="

    meson compile -C "$BUILD"

    echo "===== INSTALLING ====="

    meson install -C "$BUILD"

    echo "===== STATIC LIBRARY ====="

    ls -lh "$PREFIX/lib/libdav1d.a"

    test "$(lipo -archs "$PREFIX/lib/libdav1d.a")" = "arm64"

    echo "ARM64: PASS"

    echo "===== PKG-CONFIG ====="

    pkg-config --modversion dav1d
    pkg-config --static --libs dav1d

    echo "===== BUILD COMPLETE ====="

} 2>&1 | tee "$LOG"
