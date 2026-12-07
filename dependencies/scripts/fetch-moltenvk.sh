#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSIONS="$ROOT/../dep-versions.env"

source "$VERSIONS"

SRC="$ROOT/source/MoltenVK-${MOLTENVK_VERSION}"
LOG="$ROOT/logs/moltenvk-fetch.log"

mkdir -p "$ROOT/logs"

test "$(git -C "$SRC" rev-parse HEAD)" \
    = "$MOLTENVK_COMMIT"

# Remove duplicate MoltenVK variable definitions.
awk '
    /^MOLTENVK_[A-Z_]+=/ {
        split($0, a, "=")
        if (seen[a[1]]++) next
    }
    { print }
' "$VERSIONS" > "$VERSIONS.tmp"

mv "$VERSIONS.tmp" "$VERSIONS"

cd "$SRC"

{
    echo "===== MoltenVK ${MOLTENVK_VERSION} ====="

    echo "===== FETCHING OFFICIAL DEPENDENCIES ====="

    ./fetchDependencies --none

    echo "===== EXTERNAL SOURCE VERSIONS ====="

    for dep in \
        cereal \
        Vulkan-Headers \
        SPIRV-Cross \
        SPIRV-Tools \
        SPIRV-Tools/external/spirv-headers \
        Vulkan-Tools \
        Volk
    do
        printf '%-40s ' "$dep"
        git -C "External/$dep" rev-parse HEAD
    done

    echo "===== SOURCE STATUS ====="
    git status --short

    echo "===== RESULT: PASS ====="

} 2>&1 | tee "$LOG"
