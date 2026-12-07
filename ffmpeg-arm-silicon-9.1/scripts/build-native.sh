#!/usr/bin/env bash

set -euo pipefail

source "$(dirname "$0")/env.sh"
source "${PROJECT_ROOT}/../dep-versions.env"

NATIVE_BUILD="${BUILD_DIR}/native"
NATIVE_LOG="${LOG_DIR}/native-build.log"

mkdir -p "$NATIVE_BUILD"

# Use upstream optimization defaults.
unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
unset LIBRARY_PATH

# Isolate external dependencies.
export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="${NATIVE_BUILD}/pkgconfig"

mkdir -p "$PKG_CONFIG_LIBDIR"

cd "$NATIVE_BUILD"

{
    echo "===== FFmpeg ${FFMPEG_VERSION} ====="
    echo "Architecture: ARM64"
    echo "Platform: macOS"
    echo "Linking: Static"

    "$FFMPEG_SOURCE_DIR/configure" \
        --prefix="$OUTPUT_DIR" \
        --arch=arm64 \
        --target-os=darwin \
        --cc="$CC" \
        --cxx="$CXX" \
        --sysroot="$SDKROOT" \
        --enable-static \
        --disable-shared \
        --enable-pic \
        --disable-programs \
        --disable-avdevice \
        --disable-autodetect \
        --enable-videotoolbox \
        --enable-audiotoolbox \
        --enable-metal \
        --enable-securetransport \
        --enable-zlib \
        --enable-bzlib \
        --enable-iconv \
        --disable-doc \
        --disable-debug \
        --fatal-warnings

    echo "===== Building ====="
    make -j"$JOBS"

    echo "===== Installing ====="
    make install

    echo "===== Build Complete ====="

} 2>&1 | tee "$NATIVE_LOG"
