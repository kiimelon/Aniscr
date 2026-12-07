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

    echo "===== BATCH 03: VIDEO CODECS ====="

    run_verify dav1d \
        dependencies/scripts/verify-dav1d.sh

    run_verify SVT-AV1 \
        dependencies/scripts/verify-svt-av1.sh

    run_verify libaom \
        dependencies/scripts/verify-aom.sh

    run_verify x264 \
        dependencies/scripts/verify-x264.sh

    run_verify x265 \
        dependencies/scripts/verify-x265.sh

    run_verify OpenH264 \
        dependencies/scripts/verify-openh264.sh

    run_verify libvpx \
        dependencies/scripts/verify-vpx.sh

    echo "===== BATCH 05: EARLY LIBOGG DEPENDENCY ====="

    run_verify libogg \
        dependencies/scripts/verify-ogg.sh

    echo "===== BATCH 03: REMAINING VIDEO CODECS ====="

    run_verify libtheora \
        dependencies/scripts/verify-theora.sh

    run_verify VVdeC \
        dependencies/scripts/verify-vvdec.sh

    run_verify VVenC \
        dependencies/scripts/verify-vvenc.sh

    echo "===== BATCH 04-05 AND EARLY BROTLI ====="

    run_verify Batch-04-05 \
        dependencies/scripts/verify-04-05.sh

    echo "===== BATCH 06: GENERAL DEPENDENCIES ====="

    run_verify Batch-06 \
        dependencies/scripts/verify-06.sh

    echo "===== BATCH 07: COMPRESSION AND ARCHIVES ====="

    run_verify Batch-07 \
        dependencies/scripts/verify-07.sh

    echo "===== SUPPLEMENTARY DEPENDENCIES ====="

    run_verify Integration-02 \
        dependencies/scripts/verify-integration-02.sh

    echo "===== STATIC LIBRARY AUDIT ====="

    bash "$ROOT/scripts/audit-static-libraries.sh"

    END="$(date +%s)"

    echo "===== GLOBAL SUMMARY ====="
    echo "Verification groups: $COUNT"
    source "$ROOT/dep-versions.env"

    echo "Static archives: $VERIFIED_ARCHIVE_COUNT"
    echo "Substantive archives: $SUBSTANTIVE_ARCHIVE_COUNT"
    echo "Compatibility stubs: $COMPATIBILITY_STUB_COUNT"
    echo "Archive registry: dep-versions.env"
    echo "Elapsed time: $((END - START)) seconds"
    echo "===== GLOBAL RESULT: PASS ====="

} 2>&1 | tee "$LOG"
