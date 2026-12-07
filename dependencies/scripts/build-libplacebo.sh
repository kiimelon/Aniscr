#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/libplacebo-${LIBPLACEBO_VERSION}"
BUILD="$ROOT/build/libplacebo-${LIBPLACEBO_VERSION}"
PREFIX="$ROOT/output"
LOG="$ROOT/logs/libplacebo-build.log"

mkdir -p "$BUILD" "$PREFIX" "$ROOT/logs"

test "$(git -C "$SRC" rev-parse HEAD)" \
    = "$LIBPLACEBO_COMMIT"

source "$ROOT/.venv/bin/activate"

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
    echo "===== libplacebo ${LIBPLACEBO_VERSION} ====="

    echo "===== BUILD TOOLS ====="
    meson --version
    ninja --version
    python3 -c 'import jinja2; print("Jinja2:", jinja2.__version__)'

    echo "===== DEPENDENCIES ====="
    pkg-config --modversion lcms2
    pkg-config --modversion dovi
    pkg-config --modversion libxxhash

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
        -Dvulkan=disabled \
        -Dvk-proc-addr=disabled \
        -Dglslang=disabled \
        -Dshaderc=disabled \
        -Dd3d11=disabled \
        -Dunwind=disabled \
        -Ddemos=false \
        -Dtests=false \
        -Dbench=false \
        -Dfuzz=false

    echo "===== BUILDING ====="
    meson compile -C "$BUILD"

    echo "===== INSTALLING ====="
    meson install -C "$BUILD"

    echo "===== Build Complete ====="

} 2>&1 | tee "$LOG"
