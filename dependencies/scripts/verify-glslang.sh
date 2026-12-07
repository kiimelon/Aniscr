#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PREFIX="$ROOT/output"
STAGE="$ROOT/build/glslang-install$PREFIX"
LIBDIR="$STAGE/lib"
EXE="$ROOT/build/tests/test-glslang"

mkdir -p build/tests

LIBS=(
    libglslang.a
    libSPIRV.a
    libglslang-default-resource-limits.a
    libMachineIndependent.a
    libOSDependent.a
    libGenericCodeGen.a
)

echo "===== STATIC LIBRARIES ====="

LINK_FLAGS=()

for lib in "${LIBS[@]}"; do
    ls -lh "$LIBDIR/$lib"

    arch="$(lipo -archs "$LIBDIR/$lib")"
    test "$arch" = "arm64"

    echo "$lib: $arch PASS"

    LINK_FLAGS+=("$LIBDIR/$lib")
done

echo "===== COMPLETE STATIC LINKING ====="

xcrun clang++ \
    -arch arm64 \
    -std=c++17 \
    -Wall -Wextra -Werror \
    -I"$STAGE/include" \
    -I"$PREFIX/include" \
    tests/test-glslang.cpp \
    "${LINK_FLAGS[@]}" \
    "$PREFIX/lib/libSPIRV-Tools-opt.a" \
    "$PREFIX/lib/libSPIRV-Tools.a" \
    "$PREFIX/lib/libspirv-cross-msl.a" \
    "$PREFIX/lib/libspirv-cross-glsl.a" \
    "$PREFIX/lib/libspirv-cross-core.a" \
    -o "$EXE"

echo "===== API TEST ====="

"$EXE"

echo "===== DYNAMIC DEPENDENCIES ====="

otool -L "$EXE"

if otool -L "$EXE" | tail -n +2 |
    awk '$1 !~ /^\/usr\/lib\// &&
         $1 !~ /^\/System\/Library\// {
             print
             bad=1
         }
         END {exit bad ? 0 : 1}'
then
    echo "Unexpected dynamic dependency: FAIL"
    exit 1
fi

echo "===== WARNINGS ====="

grep -in 'warning:' logs/glslang-build.log || true

echo "===== INSTALLING VERIFIED LIBRARIES ====="

for lib in "${LIBS[@]}"; do
    cp "$LIBDIR/$lib" "$PREFIX/lib/"
done

cp -R "$STAGE/include/." "$PREFIX/include/"

echo "===== INSTALLED LIBRARIES ====="

for lib in "${LIBS[@]}"; do
    ls -lh "$PREFIX/lib/$lib"
done

echo "===== Verification Complete ====="
