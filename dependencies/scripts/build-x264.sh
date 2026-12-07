#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/x264"
BUILD="$ROOT/build/x264-${X264_VERSION}"
PREFIX="$ROOT/output"
STAGE="$ROOT/build/x264-install"
LOG="$ROOT/logs/x264-build.log"

mkdir -p "$BUILD" "$PREFIX" "$STAGE" "$ROOT/logs"

export CC="$(xcrun --find clang)"
export AR="$(xcrun --find ar)"
export RANLIB="$(xcrun --find ranlib)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
unset LIBRARY_PATH

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

{
    echo "===== x264 ${X264_VERSION} ====="

    echo "===== SOURCE INTEGRITY ====="

    test "$(git -C "$SRC" rev-parse HEAD)" = "$X264_COMMIT"
    test -z "$(git -C "$SRC" status --porcelain)"

    echo "Source integrity: PASS"

    cd "$BUILD"

    echo "===== CONFIGURING ====="

    "$SRC/configure" \
        --prefix="$PREFIX" \
        --host=aarch64-apple-darwin \
        --sysroot="$SDKROOT" \
        --enable-static \
        --enable-pic \
        --disable-cli \
        --disable-opencl \
        --disable-avs \
        --disable-swscale \
        --disable-lavf \
        --disable-ffms \
        --disable-gpac \
        --disable-lsmash \
        --bit-depth=all \
        --chroma-format=all \
        --extra-cflags="-arch arm64" \
        --extra-ldflags="-arch arm64"

    echo "===== BUILDING ====="

    make -j"$(sysctl -n hw.logicalcpu)"

    echo "===== STAGED INSTALLATION ====="

    make DESTDIR="$STAGE" install

    LIB="$STAGE$PREFIX/lib/libx264.a"

    test -f "$LIB"
    test "$(lipo -archs "$LIB")" = "arm64"

    ls -lh "$LIB"

    echo "ARM64: PASS"

    echo "===== SOURCE STATUS ====="

    test -z "$(git -C "$SRC" status --porcelain)"

    echo "Upstream source unchanged: PASS"

    echo "===== BUILD COMPLETE ====="

} 2>&1 | tee "$LOG"
