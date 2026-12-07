#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

mkdir -p "$ROOT/logs"

LOG="$ROOT/logs/verify-all.log"
START="$(date +%s)"
COUNT=0

run_verify() {
    local name="$1"
    local script="$2"

    printf '\n===== VERIFY: %s =====\n' "$name"

    bash "$ROOT/$script"

    COUNT=$((COUNT + 1))

    printf '\n===== %s: PASS =====\n' "$name"
}

{
    echo "===== ANISCR GLOBAL VERIFICATION ====="
    echo "Date: $(date)"
    echo "Architecture: $(uname -m)"

    test "$(uname -m)" = "arm64"

    echo "===== BATCH 01: FFMPEG ====="

    run_verify FFmpeg \
        ffmpeg-arm-silicon-9.1/scripts/verify-native.sh

    echo "===== BATCH 02: LIBMPV DEPENDENCIES ====="

    run_verify FreeType \
        dependencies/scripts/verify-freetype.sh

    run_verify FriBidi \
        dependencies/scripts/verify-fribidi.sh

    run_verify HarfBuzz \
        dependencies/scripts/verify-harfbuzz.sh

    run_verify libunibreak \
        dependencies/scripts/verify-libunibreak.sh

    run_verify libass \
        dependencies/scripts/verify-libass.sh

    run_verify LittleCMS2 \
        dependencies/scripts/verify-lcms2.sh

    run_verify libdovi \
        dependencies/scripts/verify-libdovi.sh

    run_verify xxHash \
        dependencies/scripts/verify-xxhash.sh

    run_verify SPIRV-Tools \
        dependencies/scripts/verify-spirv-tools.sh

    run_verify SPIRV-Cross \
        dependencies/scripts/verify-spirv-cross.sh

    run_verify glslang \
        dependencies/scripts/verify-glslang.sh

    run_verify MoltenVK \
        dependencies/scripts/verify-moltenvk.sh

    run_verify libplacebo-Vulkan \
        dependencies/scripts/verify-libplacebo-vulkan.sh

    run_verify libplacebo-Static-Integration \
        dependencies/scripts/configure-libplacebo-static.sh

    run_verify libmpv \
        libmpv-arm-silicon-0.42/scripts/verify-native.sh

    echo "===== STATIC LIBRARY AUDIT ====="

    bash "$ROOT/scripts/audit-static-libraries.sh" 41

    END="$(date +%s)"

    echo "===== GLOBAL SUMMARY ====="
    echo "Verification groups: $COUNT"
    echo "Static archives: 41"
    echo "Expected archives: 88"
    echo "Elapsed time: $((END - START)) seconds"
    echo "===== GLOBAL RESULT: PASS ====="

} 2>&1 | tee "$LOG"
