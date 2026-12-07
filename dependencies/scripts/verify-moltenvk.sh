#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

cd "$ROOT"

SRC="$ROOT/source/MoltenVK-${MOLTENVK_VERSION}"
PREFIX="$ROOT/output"

LIB="$SRC/Package/Release/MoltenVK/static/MoltenVK.xcframework/macos-arm64/libMoltenVK.a"

HEADERS="$SRC/External/Vulkan-Headers/include"
EXE="$ROOT/build/tests/test-moltenvk"

mkdir -p "$ROOT/build/tests"

echo "===== STATIC LIBRARY ====="

ls -lh "$LIB"

arch="$(lipo -archs "$LIB")"
test "$arch" = "arm64"

echo "Architecture: $arch PASS"

echo "===== VULKAN API SYMBOLS ====="

nm -gU "$LIB" |
    grep -E ' _vk(CreateInstance|GetInstanceProcAddr|EnumeratePhysicalDevices|CreateDevice)$'

echo "===== STATIC LINKING ====="

xcrun clang++ \
    -arch arm64 \
    -std=c++17 \
    -fobjc-arc \
    -mmacosx-version-min=12.0 \
    -Wall -Wextra -Werror \
    -I"$HEADERS" \
    tests/test-moltenvk.mm \
    "$LIB" \
    -framework Metal \
    -framework Foundation \
    -framework QuartzCore \
    -framework IOKit \
    -framework IOSurface \
    -framework CoreGraphics \
    -framework AppKit \
    -o "$EXE"

echo "===== VULKAN GPU TEST ====="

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

echo "===== INSTALLING VERIFIED LIBRARY ====="

mkdir -p "$PREFIX/lib" "$PREFIX/include"

cp "$LIB" "$PREFIX/lib/"

cp -R "$HEADERS/vulkan" "$PREFIX/include/"
cp -R "$HEADERS/vk_video" "$PREFIX/include/"

echo "===== INSTALLED LIBRARY ====="

ls -lh "$PREFIX/lib/libMoltenVK.a"

echo "===== BUILD WARNINGS ====="

grep -in 'warning:' logs/moltenvk-build.log || true

echo "===== Verification Complete ====="
