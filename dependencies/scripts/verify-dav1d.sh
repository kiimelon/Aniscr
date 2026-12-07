#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/output"
WORK="$ROOT/build/tests"
LIB="$PREFIX/lib/libdav1d.a"
EXE="$WORK/test-dav1d"

mkdir -p "$WORK" "$ROOT/logs"

{
    echo "===== STATIC LIBRARY ====="

    ls -lh "$LIB"
    file "$LIB"

    test "$(lipo -archs "$LIB")" = "arm64"

    echo "ARM64: PASS"

    echo "===== STATIC LINKING ====="

    xcrun clang \
        -arch arm64 \
        -std=c11 \
        -Wall -Wextra -Werror \
        -I"$PREFIX/include" \
        "$ROOT/tests/test-dav1d.c" \
        "$LIB" \
        -lm -pthread \
        -o "$EXE"

    echo "===== API TEST ====="

    "$EXE"

    echo "===== DYNAMIC DEPENDENCIES ====="

    otool -L "$EXE"

    otool -L "$EXE" | awk '
        NR > 1 &&
        $1 !~ /^\/usr\/lib\// &&
        $1 !~ /^\/System\/Library\// {
            print "Unexpected dependency:", $1
            bad=1
        }
        END {exit bad}
    '

    echo "===== WARNINGS ====="

    grep -in 'warning:' "$ROOT/logs/dav1d-build.log" || true

    echo "===== Verification Complete ====="

} 2>&1 | tee "$ROOT/logs/dav1d-verify.log"
