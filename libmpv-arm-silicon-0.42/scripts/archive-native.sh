#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

BUILD="$ROOT/build/mpv-${MPV_VERSION}-vulkan"
LOG="$ROOT/logs/mpv-archive.log"

SWIFT="$BUILD/osdep/mac/swift.o"
ARCHIVE="$BUILD/libmpv.a"
CANDIDATE="$BUILD/libmpv-native.a"

OBJECTS=("$BUILD"/libmpv.a.p/*.o)

{
    echo "===== SWIFT ARCHIVE ====="

    file "$SWIFT"
    xcrun ar -t "$SWIFT"

    echo "===== NATIVE OBJECTS ====="

    echo "Object count: ${#OBJECTS[@]}"

    test "${#OBJECTS[@]}" -gt 0

    for obj in "${OBJECTS[@]}"; do
        test "$(lipo -archs "$obj")" = "arm64"
    done

    echo "Native object architecture: PASS"

    echo "===== MERGING STATIC ARCHIVE ====="

    xcrun libtool \
        -static \
        -o "$CANDIDATE" \
        "$SWIFT" \
        "${OBJECTS[@]}"

    echo "===== ARCHIVE VERIFICATION ====="

    ls -lh "$CANDIDATE"

    file "$CANDIDATE"

    test "$(lipo -archs "$CANDIDATE")" = "arm64"

    echo "Architecture: ARM64 PASS"

    xcrun ar -t "$CANDIDATE" \
        > "$BUILD/archive-members.txt"

    echo "Archive member count:"
    wc -l < "$BUILD/archive-members.txt"

    echo "===== PUBLIC API SYMBOLS ====="

    nm -gU "$CANDIDATE" \
        > "$BUILD/archive-symbols.txt"

    for symbol in \
        mpv_create \
        mpv_initialize \
        mpv_command \
        mpv_wait_event \
        mpv_terminate_destroy \
        mpv_client_api_version \
        mpv_render_context_create
    do
        grep -E " T _${symbol}$" \
            "$BUILD/archive-symbols.txt"
    done

    echo "===== REPLACING INVALID ARCHIVE ====="

    mv "$CANDIDATE" "$ARCHIVE"

    echo "===== RESULT: PASS ====="

} 2>&1 | tee "$LOG"
