#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSIONS="$ROOT/../dep-versions.env"

VERSION="16.7.0"
REPO="https://github.com/KhronosGroup/glslang.git"
SRC="$ROOT/source/glslang-$VERSION"

if [ ! -d "$SRC" ]; then
    git clone \
        --depth 1 \
        --branch "$VERSION" \
        "$REPO" "$SRC"
fi

test "$(git -C "$SRC" describe --tags --exact-match)" \
    = "$VERSION"

COMMIT="$(git -C "$SRC" rev-parse HEAD)"

if ! grep -q '^GLSLANG_VERSION=' "$VERSIONS"; then
    cat >> "$VERSIONS" <<CONFIG
# glslang
GLSLANG_VERSION="$VERSION"
GLSLANG_REPO="$REPO"
GLSLANG_COMMIT="$COMMIT"

CONFIG
fi

echo "===== VERSION ====="
git -C "$SRC" describe --tags --exact-match

echo "===== COMMIT ====="
echo "$COMMIT"

echo "===== KNOWN GOOD DEPENDENCIES ====="
cat "$SRC/known_good.json"

echo "===== BUILD OPTIONS ====="
grep -nE 'option\(' "$SRC/CMakeLists.txt"

echo "===== EXTERNAL SPIRV-TOOLS ====="
grep -nE -B 5 -A 15 \
    'ALLOW_EXTERNAL_SPIRV_TOOLS|find_package\(SPIRV' \
    "$SRC/CMakeLists.txt"

echo "===== SOURCE STATUS ====="
git -C "$SRC" status --short

echo "===== RESULT: PASS ====="
