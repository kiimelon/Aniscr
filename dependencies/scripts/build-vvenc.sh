#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/vvenc-${VVENC_VERSION}"
BUILD="$ROOT/build/vvenc-${VVENC_VERSION}"
PREFIX="$ROOT/output"
STAGE="$ROOT/build/vvenc-install"
LOG="$ROOT/logs/vvenc-build.log"

mkdir -p "$BUILD" "$PREFIX" "$STAGE" "$ROOT/logs"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
unset LIBRARY_PATH

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

{
    echo "===== VVenC ${VVENC_VERSION} ====="

    echo "===== SOURCE INTEGRITY ====="

    test "$(git -C "$SRC" rev-parse HEAD)" = "$VVENC_COMMIT"
    test -z "$(git -C "$SRC" status --porcelain)"

    echo "Source integrity: PASS"

    echo "===== CONFIGURING ====="

    cmake \
        -S "$SRC" \
        -B "$BUILD" \
        -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_OSX_ARCHITECTURES=arm64 \
        -DCMAKE_OSX_SYSROOT="$SDKROOT" \
        -DCMAKE_OSX_DEPLOYMENT_TARGET=$ANISCR_DEPLOYMENT_TARGET \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
        -DBUILD_SHARED_LIBS=OFF \
        -DVVENC_LIBRARY_ONLY=ON \
        -DVVENC_ENABLE_LINK_TIME_OPT=OFF

    echo "===== BUILDING ====="

    cmake --build "$BUILD" \
        --parallel "$(sysctl -n hw.logicalcpu)"

    echo "===== STAGED INSTALLATION ====="

    DESTDIR="$STAGE" cmake --install "$BUILD"

    LIB="$STAGE$PREFIX/lib/libvvenc.a"

    test -f "$LIB"
    test "$(lipo -archs "$LIB")" = "arm64"

    ls -lh "$LIB"

    echo "ARM64: PASS"

    echo "===== PUBLIC HEADERS ====="

    test -f "$STAGE$PREFIX/include/vvenc/vvenc.h"

    find "$STAGE$PREFIX/include" -type f

    echo "===== SIMD CONFIGURATION ====="

    grep -iE \
        '^(VVENC_.*SIMD|VVENC_.*ARM|VVENC_.*NEON|VVENC_ENABLE_LINK_TIME_OPT|BUILD_SHARED_LIBS):' \
        "$BUILD/CMakeCache.txt" || true

    echo "===== SIMD OBJECTS ====="

    xcrun ar -t "$LIB" \
        | grep -Ei 'arm|neon|simd' || true

    echo "===== SOURCE STATUS ====="

    test -z "$(git -C "$SRC" status --porcelain)"

    echo "Upstream source unchanged: PASS"

    echo "===== BUILD COMPLETE ====="

} 2>&1 | tee "$LOG"
