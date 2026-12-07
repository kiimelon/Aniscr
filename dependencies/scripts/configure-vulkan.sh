#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/output"

mkdir -p "$PREFIX/lib/pkgconfig"

test -f "$PREFIX/lib/libMoltenVK.a"
test -f "$PREFIX/include/vulkan/vulkan.h"

cat > "$PREFIX/lib/pkgconfig/vulkan.pc" <<PC
prefix=$PREFIX
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: Vulkan
Description: Vulkan API provided by static MoltenVK
Version: 1.4.357
Libs: -L\${libdir} -lMoltenVK
Libs.private: -framework Metal -framework Foundation -framework QuartzCore -framework IOKit -framework IOSurface -framework CoreGraphics -framework AppKit -framework CoreFoundation -lc++ -lobjc
Cflags: -I\${includedir}
PC

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

echo "===== VULKAN VERSION ====="
pkg-config --modversion vulkan

echo "===== VULKAN STATIC LINK FLAGS ====="
pkg-config --static --libs vulkan

echo "===== VERSION REQUIREMENT ====="
pkg-config --atleast-version=1.4.309 vulkan

echo "Vulkan version requirement: PASS"

echo "===== PKG-CONFIG STATIC LINK TEST ====="

xcrun clang++ \
    -arch arm64 \
    -std=c++17 \
    -fobjc-arc \
    -mmacosx-version-min=$ANISCR_DEPLOYMENT_TARGET \
    $(pkg-config --cflags vulkan) \
    "$ROOT/tests/test-moltenvk.mm" \
    $(pkg-config --static --libs vulkan) \
    -o "$ROOT/build/tests/test-vulkan-pkgconfig"

echo "===== VULKAN RUNTIME TEST ====="

"$ROOT/build/tests/test-vulkan-pkgconfig"

echo "===== DYNAMIC DEPENDENCIES ====="

otool -L "$ROOT/build/tests/test-vulkan-pkgconfig"

otool -L "$ROOT/build/tests/test-vulkan-pkgconfig" |
    awk '
        NR > 1 &&
        $1 !~ /^\/usr\/lib\// &&
        $1 !~ /^\/System\/Library\// {
            print "Unexpected dependency:", $1
            bad=1
        }
        END {exit bad}
    '

echo "===== RESULT: PASS ====="
