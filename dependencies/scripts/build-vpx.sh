#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/libvpx-${VPX_VERSION}"
BUILD="$ROOT/build/libvpx-${VPX_VERSION}"
PREFIX="$ROOT/output"
STAGE="$ROOT/build/vpx-install"
LOG="$ROOT/logs/vpx-build.log"

mkdir -p "$BUILD" "$PREFIX" "$STAGE" "$ROOT/logs"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export AR="$(xcrun --find ar)"
export RANLIB="$(xcrun --find ranlib)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
unset LIBRARY_PATH

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

{
    echo "===== libvpx ${VPX_VERSION} ====="

    echo "===== SOURCE INTEGRITY ====="

    test "$(git -C "$SRC" rev-parse HEAD)" = "$VPX_COMMIT"
    test -z "$(git -C "$SRC" status --porcelain)"

    echo "Source integrity: PASS"

    cd "$BUILD"

    echo "===== CONFIGURING ====="

    "$SRC/configure" \
        --prefix="$PREFIX" \
        --libdir="$PREFIX/lib" \
        --target=arm64-darwin20-gcc \
        --enable-static \
        --disable-shared \
        --enable-pic \
        --enable-vp8 \
        --enable-vp9 \
        --enable-vp9-highbitdepth \
        --enable-runtime-cpu-detect \
        --enable-multithread \
        --disable-examples \
        --disable-tools \
        --disable-docs \
        --disable-unit-tests \
        --disable-webm-io \
        --disable-libyuv

    echo "===== BUILDING ====="

    make -j"$(sysctl -n hw.logicalcpu)"

    echo "===== STAGED INSTALLATION ====="

    make DESTDIR="$STAGE" install

    LIB="$STAGE$PREFIX/lib/libvpx.a"

    test -f "$LIB"
    test "$(lipo -archs "$LIB")" = "arm64"

    ls -lh "$LIB"

    echo "ARM64: PASS"

    echo "===== CODEC CONFIGURATION ====="

    grep -E \
        '^#define (CONFIG_VP8_ENCODER|CONFIG_VP8_DECODER|CONFIG_VP9_ENCODER|CONFIG_VP9_DECODER|CONFIG_VP9_HIGHBITDEPTH|CONFIG_RUNTIME_CPU_DETECT|CONFIG_MULTITHREAD|HAVE_NEON|HAVE_NEON_DOTPROD|HAVE_NEON_I8MM|HAVE_SVE|HAVE_SVE2) ' \
        vpx_config.h

    for feature in \
        CONFIG_VP8_ENCODER \
        CONFIG_VP8_DECODER \
        CONFIG_VP9_ENCODER \
        CONFIG_VP9_DECODER \
        CONFIG_VP9_HIGHBITDEPTH; do

        grep -q "^#define $feature 1$" vpx_config.h
    done

    echo "Required codec features: PASS"

    echo "===== SOURCE STATUS ====="

    test -z "$(git -C "$SRC" status --porcelain)"

    echo "Upstream source unchanged: PASS"

    echo "===== BUILD COMPLETE ====="

} 2>&1 | tee "$LOG"
