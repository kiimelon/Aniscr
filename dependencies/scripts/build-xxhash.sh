#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/xxHash-${XXHASH_VERSION}"
BUILD="$ROOT/build/xxhash-${XXHASH_VERSION}"
PREFIX="$ROOT/output"
LOG="$ROOT/logs/xxhash-build.log"

mkdir -p "$BUILD" "$PREFIX/lib/pkgconfig" \
    "$PREFIX/include" "$ROOT/logs"

test "$(git -C "$SRC" rev-parse HEAD)" = "$XXHASH_COMMIT"

cp -R "$SRC/." "$BUILD/"

export CC="$(xcrun --find clang)"
export AR="$(xcrun --find ar)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

unset CFLAGS CPPFLAGS LDFLAGS

{
    echo "===== xxHash ${XXHASH_VERSION} ====="

    make -C "$BUILD" \
        CC="$CC" \
        AR="$AR" \
        MOREFLAGS="-arch arm64 -mcpu=$ANISCR_CPU_BASELINE -isysroot $SDKROOT" \
        libxxhash.a

    cp "$BUILD/libxxhash.a" "$PREFIX/lib/"
    cp "$SRC/xxhash.h" "$PREFIX/include/"

    cat > "$PREFIX/lib/pkgconfig/libxxhash.pc" <<PC
prefix=$PREFIX
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: xxHash
Description: Extremely fast hash algorithm
Version: $XXHASH_VERSION
Libs: -L\${libdir} -lxxhash
Cflags: -I\${includedir}
PC

    echo "===== Build Complete ====="

} 2>&1 | tee "$LOG"
