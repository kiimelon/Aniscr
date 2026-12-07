#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/glslang-${GLSLANG_VERSION}"
BUILD="$ROOT/build/glslang-${GLSLANG_VERSION}"
PREFIX="$ROOT/output"
STAGE="$ROOT/build/glslang-install"
SPIRV="$ROOT/build/spirv-tools-install$PREFIX"
LOG="$ROOT/logs/glslang-build.log"

mkdir -p "$BUILD" "$STAGE" "$ROOT/logs"

test "$(git -C "$SRC" rev-parse HEAD)" \
    = "$GLSLANG_COMMIT"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH LIBRARY_PATH
unset CMAKE_PREFIX_PATH

{
    echo "===== glslang ${GLSLANG_VERSION} ====="

    echo "===== CONFIGURING ====="

    cmake -S "$SRC" -B "$BUILD" \
        -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_OSX_ARCHITECTURES=arm64 \
        -DCMAKE_OSX_SYSROOT="$SDKROOT" \
        -DCMAKE_OSX_DEPLOYMENT_TARGET=$ANISCR_DEPLOYMENT_TARGET \
        -DCMAKE_PREFIX_PATH="$SPIRV" \
        -DCMAKE_FIND_USE_PACKAGE_REGISTRY=OFF \
        -DCMAKE_FIND_USE_SYSTEM_PACKAGE_REGISTRY=OFF \
        -DSPIRV-Tools_DIR="$SPIRV/lib/cmake/SPIRV-Tools" \
        -DSPIRV-Tools-opt_DIR="$SPIRV/lib/cmake/SPIRV-Tools-opt" \
        -DBUILD_SHARED_LIBS=OFF \
        -DBUILD_EXTERNAL=OFF \
        -DALLOW_EXTERNAL_SPIRV_TOOLS=ON \
        -DENABLE_SPIRV=ON \
        -DENABLE_OPT=ON \
        -DENABLE_HLSL=ON \
        -DENABLE_GLSLANG_BINARIES=OFF \
        -DGLSLANG_TESTS=OFF \
        -DGLSLANG_ENABLE_INSTALL=ON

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
