#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

LIB="$ROOT/output/lib/libplacebo.a"
EXE="$ROOT/build/tests/test-libplacebo"

mkdir -p build/tests

echo "===== STATIC LIBRARY ====="

ls -lh "$LIB"
file "$LIB"
lipo -archs "$LIB"

test "$(lipo -archs "$LIB")" = "arm64"

echo "===== FEATURES ====="

cat output/include/libplacebo/config.h

echo "===== XXHASH SYMBOLS ====="

nm -u "$LIB" | grep -E 'XXH' || true

echo "===== STATIC LINKING ====="

xcrun clang \
    -arch arm64 \
    -Wall -Wextra -Werror \
    -DPL_STATIC \
    -DPL_HAVE_PTHREAD \
    -I"$ROOT/output/include" \
    tests/test-libplacebo.c \
    "$LIB" \
    "$ROOT/output/lib/liblcms2.a" \
    "$ROOT/output/lib/libdovi.a" \
    "$ROOT/output/lib/libxxhash.a" \
    -framework OpenGL \
    -liconv \
    -ldl \
    -lm \
    -lpthread \
    -lc++ \
    -o "$EXE"

echo "===== API TEST ====="

"$EXE"

echo "===== DYNAMIC DEPENDENCIES ====="

otool -L "$EXE"

echo "===== EXECUTABLE SIZE ====="

ls -lh "$EXE"

echo "===== WARNINGS ====="

grep -in 'warning:' logs/libplacebo-build.log || true

echo "===== Verification Complete ====="
