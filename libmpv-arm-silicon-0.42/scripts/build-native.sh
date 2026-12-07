#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$(cd "$ROOT/.." && pwd)"

source "$PROJECT/dep-versions.env"

SRC="$ROOT/source/mpv-${MPV_VERSION}"
BUILD="$ROOT/build/mpv-${MPV_VERSION}-vulkan"
PREFIX="$ROOT/output"

FFMPEG="$PROJECT/ffmpeg-arm-silicon-9.1/output"
DEPS="$PROJECT/dependencies/output"

LOG="$ROOT/logs/mpv-build-vulkan.log"

mkdir -p "$BUILD" "$PREFIX" "$ROOT/logs"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

export CFLAGS="-arch arm64 -isysroot $SDKROOT"
export CXXFLAGS="$CFLAGS"
export LDFLAGS="-arch arm64 -isysroot $SDKROOT -liconv"

unset CPPFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
unset LIBRARY_PATH

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$FFMPEG/lib/pkgconfig:$DEPS/lib/pkgconfig"

{
    echo "===== libmpv ${MPV_VERSION} ====="

    echo "===== REQUIRED DEPENDENCIES ====="

    for dep in \
        libavcodec \
        libavformat \
        libavutil \
        libavfilter \
        libswscale \
        libswresample \
        libass \
        libplacebo \
        vulkan \
        lcms2
    do
        printf '%-16s ' "$dep"
        pkg-config --modversion "$dep"
    done

    echo "===== VULKAN FEATURE ====="

    test "$(pkg-config --variable=pl_has_vulkan libplacebo)" = "1"

    echo "libplacebo Vulkan: PASS"

    echo "===== CONFIGURING ====="

    SETUP_ARGS=()

    if [ -f "$BUILD/meson-private/coredata.dat" ]; then
        SETUP_ARGS+=(--reconfigure)
    fi

    meson setup "${SETUP_ARGS[@]}" "$BUILD" "$SRC" \
        --prefix="$PREFIX" \
        --libdir=lib \
        --default-library=static \
        --buildtype=release \
        --wrap-mode=nofallback \
        -Dprefer_static=true \
        -Dauto_features=disabled \
        -Dlibmpv=true \
        -Dcplayer=false \
        -Diconv=enabled \
        -Dcoreaudio=enabled \
        -Dcocoa=enabled \
        -Dgl=enabled \
        -Dgl-cocoa=enabled \
        -Dvideotoolbox-gl=enabled \
        -Dswift-build=enabled \
        -Dmacos-cocoa-cb=enabled \
        -Dvulkan=enabled \
        -Dlcms2=enabled

    echo "===== METAL LAYER SOURCE CHECK ====="

    grep -n 'metal_layer.swift' "$BUILD/build.ninja"

    echo "===== BUILDING ====="

    meson compile -C "$BUILD"

    echo "===== NATIVE STATIC ARCHIVE ====="

    bash "$ROOT/scripts/archive-native.sh"

    echo "===== INSTALLING ====="

    meson install -C "$BUILD" --no-rebuild

    echo "===== STATIC LIBRARY ====="

    ls -lh "$PREFIX/lib/libmpv.a"

    test "$(lipo -archs "$PREFIX/lib/libmpv.a")" = "arm64"

    echo "ARM64: PASS"

    echo "===== DYNAMIC LIBRARIES ====="

    find "$PREFIX" -name '*.dylib'

    echo "===== PKG-CONFIG ====="

    cat "$PREFIX/lib/pkgconfig/mpv.pc"

    echo "===== SOURCE STATUS ====="

    git -C "$SRC" status --short 2>/dev/null || true

    echo "===== Build Complete ====="

} 2>&1 | tee "$LOG"
