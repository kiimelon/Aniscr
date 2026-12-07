#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/libogg-${OGG_VERSION}"
BUILD="$ROOT/build/libogg-${OGG_VERSION}"
PREFIX="$ROOT/output"
STAGE="$ROOT/build/ogg-install"
LOG="$ROOT/logs/ogg-build.log"

mkdir -p "$BUILD" "$PREFIX" "$STAGE" "$ROOT/logs"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

export CFLAGS="-arch arm64 -mcpu=$ANISCR_CPU_BASELINE -isysroot $SDKROOT"
export CXXFLAGS="$CFLAGS"
export LDFLAGS="$CFLAGS"

unset CPPFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
unset LIBRARY_PATH

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

{
    echo "===== libogg ${OGG_VERSION} ====="

    echo "===== SOURCE INTEGRITY ====="

    ACTUAL="$(shasum -a 256 \
        "$ROOT/local/libogg-${OGG_VERSION}.tar.xz" \
        | awk '{print $1}')"

    test "$ACTUAL" = "$OGG_SHA256"

    echo "SHA256: PASS"

    cd "$BUILD"

    echo "===== CONFIGURING ====="

    "$SRC/configure" \
        --prefix="$PREFIX" \
        --enable-static \
        --disable-shared \
        --with-pic

    echo "===== BUILDING ====="

    make -j"$(sysctl -n hw.logicalcpu)"

    echo "===== UPSTREAM TESTS ====="

    make check

    echo "===== STAGED INSTALLATION ====="

    make DESTDIR="$STAGE" install

    LIB="$STAGE$PREFIX/lib/libogg.a"

    test -f "$LIB"
    test "$(lipo -archs "$LIB")" = "arm64"

    ls -lh "$LIB"

    echo "ARM64: PASS"

    echo "===== BUILD COMPLETE ====="

} 2>&1 | tee "$LOG"
