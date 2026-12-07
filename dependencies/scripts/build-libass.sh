#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/libass-${LIBASS_VERSION}"
BUILD="$ROOT/build/libass-${LIBASS_VERSION}"
PREFIX="$ROOT/output"
LOG="$ROOT/logs/libass-build.log"

mkdir -p "$BUILD" "$PREFIX" "$ROOT/logs"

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

# Include transitive dependencies of static libraries.
export PKG_CONFIG="pkg-config --static"

JOBS="$(sysctl -n hw.logicalcpu)"

cd "$BUILD"

{
    echo "===== libass ${LIBASS_VERSION} ====="

    "$SRC/configure" \
        --prefix="$PREFIX" \
        --enable-static \
        --disable-shared \
        --disable-fontconfig \
        --enable-coretext \
        --enable-libunibreak

    echo "===== Building ====="
    make -j"$JOBS"

    echo "===== Installing ====="
    make install

    echo "===== Build Complete ====="

} 2>&1 | tee "$LOG"
