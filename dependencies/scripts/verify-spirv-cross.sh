#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PREFIX="$ROOT/output"
STAGE="$ROOT/build/spirv-cross-install$PREFIX"
LIBDIR="$STAGE/lib"
EXE="$ROOT/build/tests/test-spirv-cross"

mkdir -p build/tests

LIBS=(
    libspirv-cross-c.a
    libspirv-cross-msl.a
    libspirv-cross-hlsl.a
    libspirv-cross-cpp.a
    libspirv-cross-reflect.a
    libspirv-cross-util.a
    libspirv-cross-glsl.a
    libspirv-cross-core.a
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
    -I"$PREFIX/include" \
    -I"$STAGE/include/spirv_cross" \
    tests/test-spirv-cross.cpp \
    "${LINK_FLAGS[@]}" \
    "$PREFIX/lib/libSPIRV-Tools.a" \
    -o "$EXE"

echo "===== API TEST ====="

"$EXE"

echo "===== DYNAMIC DEPENDENCIES ====="

otool -L "$EXE"

echo "===== WARNINGS ====="

grep -in 'warning:' logs/spirv-cross-build.log || true

echo "===== Verification Complete ====="
