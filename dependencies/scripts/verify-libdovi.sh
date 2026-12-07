#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

LIB="$ROOT/output/lib/libdovi.a"
EXE="$ROOT/build/tests/test-libdovi"

mkdir -p build/tests

echo "===== STATIC LIBRARY ====="

ls -lh "$LIB"
file "$LIB"
lipo -archs "$LIB"

test "$(lipo -archs "$LIB")" = "arm64"

echo "===== STATIC LINKING ====="

xcrun clang \
    -arch arm64 \
    -Wall -Wextra -Werror \
    -I"$ROOT/output/include" \
    tests/test-libdovi.c \
    "$LIB" \
    -liconv \
    -lSystem \
    -lc \
    -lm \
    -o "$EXE"

echo "===== API TEST ====="

"$EXE"

echo "===== DYNAMIC DEPENDENCIES ====="

otool -L "$EXE"

echo "===== WARNINGS ====="

grep -in 'warning:' logs/libdovi-build.log || true

echo "===== Verification Complete ====="
