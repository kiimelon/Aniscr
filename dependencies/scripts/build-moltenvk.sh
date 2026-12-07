#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/MoltenVK-${MOLTENVK_VERSION}"
BUILD="$ROOT/build/MoltenVK-${MOLTENVK_VERSION}"
LOG="$ROOT/logs/moltenvk-build.log"
CONFIG="$BUILD/arm64.xcconfig"

mkdir -p "$BUILD" "$ROOT/logs"

test "$(git -C "$SRC" rev-parse HEAD)" \
    = "$MOLTENVK_COMMIT"

cat > "$CONFIG" <<'XCCONFIG'
ARCHS = arm64
ONLY_ACTIVE_ARCH = YES
MACOSX_DEPLOYMENT_TARGET = 12.0
XCCONFIG

export XCODE_XCCONFIG_FILE="$CONFIG"

cd "$SRC"

{
    echo "===== MoltenVK ${MOLTENVK_VERSION} ====="

    echo "===== ARM64 BUILD CONFIGURATION ====="

    cat "$CONFIG"

    echo "===== BUILDING OFFICIAL DEPENDENCIES ====="

    ./fetchDependencies --macos --keep-cache -v

    echo "===== BUILDING MOLTENVK ====="

    xcodebuild \
        -project MoltenVKPackaging.xcodeproj \
        -scheme "MoltenVK Package (macOS only)" \
        -destination "generic/platform=macOS" \
        -configuration Release \
        -derivedDataPath "$BUILD/DerivedData" \
        'GCC_PREPROCESSOR_DEFINITIONS=$(inherited) MVK_HIDE_VULKAN_SYMBOLS=0' \
        build

    echo "===== STATIC LIBRARIES ====="

    find "$SRC/Package" "$BUILD" \
        -type f -name 'libMoltenVK.a' \
        -exec ls -lh {} \; \
        -exec lipo -archs {} \;

    echo "===== SOURCE STATUS ====="

    git status --short

    echo "===== Build Complete ====="

} 2>&1 | tee "$LOG"
