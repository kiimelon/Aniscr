#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/MoltenVK-${MOLTENVK_VERSION}/External/SPIRV-Cross"
BUILD="$ROOT/build/spirv-cross"
PREFIX="$ROOT/output"
STAGE="$ROOT/build/spirv-cross-install"
LOG="$ROOT/logs/spirv-cross-build.log"

mkdir -p "$BUILD" "$STAGE" "$ROOT/logs"

test "$(git -C "$SRC" rev-parse HEAD)" \
    = "6c09849fe88c48eaed08413aa022aaa136a3a057"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH LIBRARY_PATH

{
    echo "===== SPIRV-Cross ====="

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
        -DSPIRV_CROSS_STATIC=ON \
        -DSPIRV_CROSS_SHARED=OFF \
        -DSPIRV_CROSS_CLI=OFF \
        -DSPIRV_CROSS_ENABLE_TESTS=OFF \
        -DSPIRV_CROSS_ENABLE_GLSL=ON \
        -DSPIRV_CROSS_ENABLE_HLSL=ON \
        -DSPIRV_CROSS_ENABLE_MSL=ON \
        -DSPIRV_CROSS_ENABLE_CPP=ON \
        -DSPIRV_CROSS_ENABLE_REFLECT=ON \
        -DSPIRV_CROSS_ENABLE_C_API=ON \
        -DSPIRV_CROSS_ENABLE_UTIL=ON \
        -DSPIRV_CROSS_SKIP_INSTALL=OFF

    echo "===== BUILDING ====="

    cmake --build "$BUILD" \
        --parallel "$(sysctl -n hw.logicalcpu)"

    echo "===== STAGING INSTALLATION ====="

    DESTDIR="$STAGE" cmake --install "$BUILD"

    echo "===== STATIC LIBRARIES ====="

    find "$STAGE" -type f -name '*.a' \
        -exec ls -lh {} \; \
        -exec lipo -archs {} \;

    echo "===== DYNAMIC LIBRARIES ====="

    find "$STAGE" -name '*.dylib'

    echo "===== Build Complete ====="

} 2>&1 | tee "$LOG"
