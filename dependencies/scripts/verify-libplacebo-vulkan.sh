#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PREFIX="$ROOT/output"
STAGE="$ROOT/build/libplacebo-vulkan-install$PREFIX"
LIB="$STAGE/lib/libplacebo.a"

OBJ="$ROOT/build/tests/test-libplacebo-vulkan.o"
EXE="$ROOT/build/tests/test-libplacebo-vulkan"

mkdir -p "$ROOT/build/tests"

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

echo "===== STATIC LIBRARY ====="

ls -lh "$LIB"

test "$(lipo -archs "$LIB")" = "arm64"

echo "ARM64: PASS"

echo "===== COMPILING API TEST ====="

xcrun clang \
    -arch arm64 \
    -std=c11 \
    -DPL_STATIC \
    -DPL_HAVE_PTHREAD \
    -I"$STAGE/include" \
    -I"$PREFIX/include" \
    -c tests/test-libplacebo-vulkan.c \
    -o "$OBJ"

echo "===== STATIC LINKING ====="

xcrun clang++ \
    -arch arm64 \
    "$OBJ" \
    "$LIB" \
    "$PREFIX/lib/libglslang.a" \
    "$PREFIX/lib/libSPIRV.a" \
    "$PREFIX/lib/libglslang-default-resource-limits.a" \
    "$PREFIX/lib/libSPIRV-Tools-opt.a" \
    "$PREFIX/lib/libSPIRV-Tools.a" \
    "$PREFIX/lib/liblcms2.a" \
    "$PREFIX/lib/libdovi.a" \
    "$PREFIX/lib/libxxhash.a" \
    $(pkg-config --static --libs vulkan) \
    -framework OpenGL \
    -liconv \
    -ldl \
    -lm \
    -lpthread \
    -o "$EXE"

echo "===== GPU TEST ====="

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

echo "===== BACKING UP PREVIOUS VERSION ====="

BACKUP="$ROOT/build/libplacebo-opengl-backup"

mkdir -p "$BACKUP/lib/pkgconfig" "$BACKUP/include"

if [ ! -f "$BACKUP/lib/libplacebo.a" ]; then
    cp "$PREFIX/lib/libplacebo.a" "$BACKUP/lib/"
fi

if [ ! -f "$BACKUP/lib/pkgconfig/libplacebo.pc" ]; then
    cp "$PREFIX/lib/pkgconfig/libplacebo.pc" "$BACKUP/lib/pkgconfig/"
fi
if [ ! -d "$BACKUP/include/libplacebo" ]; then
    cp -R "$PREFIX/include/libplacebo" "$BACKUP/include/"
fi

echo "===== INSTALLING VULKAN VERSION ====="

cp "$LIB" "$PREFIX/lib/"
cp -R "$STAGE/include/libplacebo/." "$PREFIX/include/libplacebo/"
cp "$STAGE/lib/pkgconfig/libplacebo.pc" "$PREFIX/lib/pkgconfig/"

echo "===== INSTALLED FEATURES ====="

grep 'PL_HAVE_' "$PREFIX/include/libplacebo/config.h"

echo "===== PKG-CONFIG ====="

pkg-config --static --libs libplacebo

echo "===== Verification Complete ====="
