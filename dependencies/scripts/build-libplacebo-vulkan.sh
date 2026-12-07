#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"
source "$ROOT/.venv/bin/activate"

SRC="$ROOT/source/libplacebo-${LIBPLACEBO_VERSION}"
BUILD="$ROOT/build/libplacebo-${LIBPLACEBO_VERSION}-vulkan"
PREFIX="$ROOT/output"
STAGE="$ROOT/build/libplacebo-vulkan-install"
LOG="$ROOT/logs/libplacebo-vulkan-build.log"

mkdir -p "$BUILD" "$STAGE" "$ROOT/logs"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

export CFLAGS="-arch arm64 -mcpu=$ANISCR_CPU_BASELINE -isysroot $SDKROOT -I$PREFIX/include"
export CXXFLAGS="$CFLAGS"
export LDFLAGS="-arch arm64 -mcpu=$ANISCR_CPU_BASELINE -isysroot $SDKROOT -L$PREFIX/lib"

unset CPPFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
unset LIBRARY_PATH

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

{
    echo "===== libplacebo ${LIBPLACEBO_VERSION} ====="

    echo "===== VULKAN DEPENDENCY ====="

    pkg-config --modversion vulkan
    pkg-config --static --libs vulkan

    echo "===== GLSLANG DEPENDENCIES ====="

    for lib in \
        libglslang.a \
        libSPIRV.a \
        libSPIRV-Tools.a \
        libSPIRV-Tools-opt.a \
        libglslang-default-resource-limits.a
    do
        test -f "$PREFIX/lib/$lib"
        ls -lh "$PREFIX/lib/$lib"
    done

    echo "===== CONFIGURING ====="

    meson setup "$BUILD" "$SRC" \
        --prefix="$PREFIX" \
        --libdir=lib \
        --default-library=static \
        --buildtype=release \
        --wrap-mode=nofallback \
        -Dprefer_static=true \
        -Dauto_features=disabled \
        -Dopengl=enabled \
        -Dgl-proc-addr=enabled \
        -Dlcms=enabled \
        -Ddovi=enabled \
        -Dlibdovi=enabled \
        -Dxxhash=enabled \
        -Dvulkan=enabled \
        -Dvk-proc-addr=enabled \
        -Dglslang=enabled \
        -Dvulkan-sdk="$PREFIX" \
        -Dshaderc=disabled \
        -Dd3d11=disabled \
        -Dunwind=disabled \
        -Ddemos=false \
        -Dtests=false \
        -Dbench=false \
        -Dfuzz=false

    echo "===== BUILDING ====="

    meson compile -C "$BUILD"

    echo "===== STAGING INSTALLATION ====="

    DESTDIR="$STAGE" meson install -C "$BUILD"

    echo "===== STATIC LIBRARY ====="

    find "$STAGE" -name 'libplacebo.a' \
        -exec ls -lh {} \; \
        -exec lipo -archs {} \;

    echo "===== FEATURE CONFIGURATION ====="

    grep -E 'PL_HAVE_' \
        "$STAGE$PREFIX/include/libplacebo/config.h"

    echo "===== PKG-CONFIG ====="

    cat "$STAGE$PREFIX/lib/pkgconfig/libplacebo.pc"

    echo "===== SOURCE STATUS ====="

    git -C "$SRC" status --short

    echo "===== Build Complete ====="

} 2>&1 | tee "$LOG"
