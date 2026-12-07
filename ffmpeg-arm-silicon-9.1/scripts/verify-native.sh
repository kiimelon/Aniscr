#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/output"
WORK="$ROOT/build/tests"
EXE="$WORK/test-static"

mkdir -p "$WORK" "$ROOT/logs"

{
    echo "===== FFmpeg STATIC VERIFICATION ====="

    LIBS=()

    for lib in \
        avfilter \
        avformat \
        avcodec \
        swresample \
        swscale \
        avutil
    do
        path="$PREFIX/lib/lib${lib}.a"

        test "$(lipo -archs "$path")" = "arm64"

        LIBS+=("$path")

        echo "lib${lib}.a: ARM64 PASS"
    done

    echo "===== STATIC LINKING ====="

    xcrun clang \
        -arch arm64 \
        -I"$PREFIX/include" \
        "$ROOT/tests/test-static.c" \
        "${LIBS[@]}" \
        -framework Metal \
        -framework VideoToolbox \
        -framework CoreFoundation \
        -framework CoreMedia \
        -framework CoreVideo \
        -framework CoreServices \
        -framework Security \
        -framework AudioToolbox \
        -lm -lz -lbz2 -liconv -pthread \
        -o "$EXE"

    echo "===== API TEST ====="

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

    echo "===== RESULT: PASS ====="

} 2>&1 | tee "$ROOT/logs/ffmpeg-verify.log"
