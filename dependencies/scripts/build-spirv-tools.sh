#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/MoltenVK-${MOLTENVK_VERSION}/External/SPIRV-Tools"
BUILD="$ROOT/build/spirv-tools"
STAGE="$ROOT/build/spirv-tools-install"
PREFIX="$ROOT/output"
LOG="$ROOT/logs/spirv-tools-build.log"

mkdir -p "$BUILD" "$STAGE" "$ROOT/logs"

test "$(git -C "$SRC" rev-parse HEAD)" \
    = "0d6fd73ca73830ccab5fa1f00ed5ed40124e2c55"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH LIBRARY_PATH

{
    echo "===== SPIRV-Tools ====="

    echo "===== CONFIGURING ====="

    cmake -S "$SRC" -B "$BUILD" \
        -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_OSX_ARCHITECTURES=arm64 \
        -DCMAKE_OSX_SYSROOT="$SDKROOT" \
        -DCMAKE_OSX_DEPLOYMENT_TARGET=$ANISCR_DEPLOYMENT_TARGET \
        -DBUILD_SHARED_LIBS=OFF \
        -DSPIRV_TOOLS_BUILD_STATIC=ON \
        -DSPIRV_SKIP_EXECUTABLES=ON \
        -DSPIRV_SKIP_TESTS=ON \
        -DSPIRV_BUILD_FUZZER=OFF \
        -DSPIRV_BUILD_LIBFUZZER_TARGETS=OFF \
        -DSPIRV_BUILD_COMPRESSION=OFF \
        -DSPIRV_WERROR=ON \
        -DSKIP_SPIRV_TOOLS_INSTALL=OFF

    echo "===== BUILDING ====="

    cmake --build "$BUILD" \
        --parallel "$(sysctl -n hw.logicalcpu)"

    echo "===== STAGING INSTALLATION ====="

    DESTDIR="$STAGE" cmake --install "$BUILD"

    echo "===== STATIC LIBRARIES ====="

    find "$STAGE" -type f -name '*.a' \
        -exec ls -lh {} \; \
        -exec lipo -archs {} \;

    echo "===== SHARED LIBRARIES ====="

    find "$STAGE" -name '*.dylib'

    echo "===== Build Complete ====="

} 2>&1 | tee "$LOG"
