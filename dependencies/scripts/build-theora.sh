#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/libtheora-${THEORA_VERSION}"
BUILD="$ROOT/build/libtheora-${THEORA_VERSION}"
PREFIX="$ROOT/output"
STAGE="$ROOT/build/theora-install"
LOG="$ROOT/logs/theora-build.log"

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

export PKG_CONFIG="pkg-config --static"

{
    echo "===== libtheora ${THEORA_VERSION} ====="

    echo "===== SOURCE INTEGRITY ====="

    ACTUAL="$(shasum -a 256 \
        "$ROOT/local/libtheora-${THEORA_VERSION}.tar.gz" \
        | awk '{print $1}')"

    test "$ACTUAL" = "$THEORA_SHA256"

    echo "SHA256: PASS"

    echo "===== LIBOGG DEPENDENCY ====="

    pkg-config --modversion ogg
    pkg-config --static --libs ogg

    test -f "$PREFIX/lib/libogg.a"
    test "$(lipo -archs "$PREFIX/lib/libogg.a")" = "arm64"

    cd "$BUILD"

    echo "===== CONFIGURING ====="

    "$SRC/configure" \
        --prefix="$PREFIX" \
        --enable-static \
        --disable-shared \
        --disable-examples \
        --disable-spec \
        --with-pic

    echo "===== BUILDING ====="

    make -j"$(sysctl -n hw.logicalcpu)"

    echo "===== UPSTREAM TESTS ====="

    make check

    echo "===== STAGED INSTALLATION ====="

    make DESTDIR="$STAGE" install

    echo "===== STATIC LIBRARIES ====="

    for name in libtheora libtheoraenc libtheoradec; do

        LIB="$STAGE$PREFIX/lib/$name.a"

        test -f "$LIB"
        test ! -L "$LIB"

        ls -lh "$LIB"

        test "$(lipo -archs "$LIB")" = "arm64"

        echo "$name ARM64: PASS"

    done

    echo "===== BUILD COMPLETE ====="

} 2>&1 | tee "$LOG"
