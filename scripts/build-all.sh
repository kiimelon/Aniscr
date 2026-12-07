#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

MODE="${1:---plan}"

FF="ffmpeg-arm-silicon-9.1/scripts"
DEPS="dependencies/scripts"
MPV="libmpv-arm-silicon-0.42/scripts"

COUNT=0

case "$MODE" in
    --plan|--build|--verify)
        ;;
    *)
        echo "Usage: $0 [--plan|--build|--verify]"
        exit 1
        ;;
esac

if [ "$MODE" = "--verify" ]; then
    exec bash "$ROOT/scripts/verify-all.sh"
fi

run_step() {
    local name="$1"
    local script="$2"

    test -f "$ROOT/$script"

    bash -n "$ROOT/$script"

    COUNT=$((COUNT + 1))

    printf '\n[%02d] %s\n' "$COUNT" "$name"
    echo "Script: $script"

    if [ "$MODE" = "--build" ]; then
        (
            cd "$(dirname "$ROOT/$script")/.."
            bash "$ROOT/$script"
        )

        echo "$name: PASS"
    else
        echo "Preflight: PASS"
    fi
}

mkdir -p "$ROOT/logs"

{
    echo "===== ANISCR BUILD PIPELINE ====="
    echo "Mode: $MODE"
    echo "Architecture: $(uname -m)"

    test "$(uname -m)" = "arm64"

    echo "===== BATCH 01 ====="

    run_step "Build FFmpeg" \
        "$FF/build-native.sh"

    run_step "Verify FFmpeg" \
        "$FF/verify-native.sh"

    echo "===== BATCH 02 ====="

    for lib in \
        freetype \
        fribidi \
        harfbuzz \
        libunibreak \
        libass \
        lcms2 \
        libdovi \
        xxhash \
        spirv-tools \
        spirv-cross \
        glslang \
        moltenvk
    do
        run_step "Build $lib" \
            "$DEPS/build-$lib.sh"

        run_step "Verify $lib" \
            "$DEPS/verify-$lib.sh"
    done

    run_step "Configure Vulkan" \
        "$DEPS/configure-vulkan.sh"

    run_step "Build libplacebo Vulkan" \
        "$DEPS/build-libplacebo-vulkan.sh"

    run_step "Verify libplacebo Vulkan" \
        "$DEPS/verify-libplacebo-vulkan.sh"

    run_step "Configure libplacebo static linking" \
        "$DEPS/configure-libplacebo-static.sh"

    run_step "Build libmpv" \
        "$MPV/build-native.sh"

    run_step "Verify libmpv" \
        "$MPV/verify-native.sh"

    echo "===== BATCH 03: VIDEO CODECS ====="

    for lib in \
        dav1d \
        svt-av1 \
        aom \
        x264 \
        x265 \
        openh264 \
        vpx
    do
        run_step "Build $lib" \
            "$DEPS/build-$lib.sh"

        run_step "Verify $lib" \
            "$DEPS/verify-$lib.sh"
    done

    echo "===== BATCH 05: EARLY LIBOGG DEPENDENCY ====="

    run_step "Build libogg" \
        "$DEPS/build-ogg.sh"

    run_step "Verify libogg" \
        "$DEPS/verify-ogg.sh"

    echo "===== BATCH 03: REMAINING VIDEO CODECS ====="

    for lib in \
        theora \
        vvdec \
        vvenc
    do
        run_step "Build $lib" \
            "$DEPS/build-$lib.sh"

        run_step "Verify $lib" \
            "$DEPS/verify-$lib.sh"
    done

    echo "===== BATCH 04: IMAGE PROCESSING ====="

    export ANISCR_DEFER_GLOBAL_AUDIT=1

    run_step "Build and verify Batch 04-A" \
        "$DEPS/run-04-a.sh"

    run_step "Build and verify Batch 04-B and Brotli" \
        "$DEPS/run-04-b.sh"

    echo "===== BATCH 05: AUDIO PROCESSING ====="

    run_step "Build and verify Batch 05-A" \
        "$DEPS/run-05-a.sh"

    run_step "Build and verify Batch 05-B" \
        "$DEPS/run-05-b.sh"

    echo "===== BATCH 06: GENERAL DEPENDENCIES ====="

    run_step "Build and verify Batch 06-A" \
        "$DEPS/run-06-a.sh"

    run_step "Build and verify Batch 06-B" \
        "$DEPS/run-06-b.sh"

    echo "===== BATCH 07: COMPRESSION AND ARCHIVES ====="

    run_step "Build and verify Batch 07-A" \
        "$DEPS/run-07-a.sh"

    run_step "Build and verify Batch 07-B" \
        "$DEPS/run-07-b.sh"

    echo "===== SUPPLEMENTARY DEPENDENCIES ====="

    run_step "Build supplementary dependencies" \
        "$DEPS/run-integration-02.sh"

    unset ANISCR_DEFER_GLOBAL_AUDIT

    run_step "Global verification" \
        "scripts/verify-all.sh"

    echo "===== PIPELINE SUMMARY ====="
    echo "Steps: $COUNT"
    echo "Mode: $MODE"

    if [ "$MODE" = "--plan" ]; then
        echo "No libraries rebuilt."
        echo "===== PREFLIGHT RESULT: PASS ====="
    else
        echo "===== BUILD RESULT: PASS ====="
    fi

} 2>&1 | tee "$ROOT/logs/build-all.log"
