#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PREFIX="$ROOT/output"
STAGE="$ROOT/build/spirv-tools-install$PREFIX"
LIBDIR="$STAGE/lib"
EXE="$ROOT/build/tests/test-spirv-tools"

mkdir -p build/tests

LIBS=(
    libSPIRV-Tools-diff.a
    libSPIRV-Tools-lint.a
    libSPIRV-Tools-reduce.a
    libSPIRV-Tools-link.a
    libSPIRV-Tools-opt.a
    libSPIRV-Tools.a
)

echo "===== STATIC LIBRARIES ====="

LINK_FLAGS=()

for lib in "${LIBS[@]}"; do
    ls -lh "$LIBDIR/$lib"

    arch="$(lipo -archs "$LIBDIR/$lib")"

    test "$arch" = "arm64"

    echo "$lib: $arch PASS"

    LINK_FLAGS+=("-Wl,-force_load,$LIBDIR/$lib")
done

echo "===== COMPLETE STATIC LINKING ====="

xcrun clang++ \
    -arch arm64 \
    -std=c++17 \
    -Wall -Wextra -Werror \
    -I"$STAGE/include" \
    tests/test-spirv-tools.cpp \
    "${LINK_FLAGS[@]}" \
    -o "$EXE"

echo "===== API TEST ====="

"$EXE"

echo "===== DYNAMIC DEPENDENCIES ====="

otool -L "$EXE"

echo "===== WARNINGS ====="

grep -in 'warning:' logs/spirv-tools-build.log || true

echo "===== Verification Complete ====="
