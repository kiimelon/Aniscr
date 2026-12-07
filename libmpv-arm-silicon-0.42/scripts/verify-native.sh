#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$(cd "$ROOT/.." && pwd)"

PREFIX="$ROOT/output"
FFMPEG="$PROJECT/ffmpeg-arm-silicon-9.1/output"
DEPS="$PROJECT/dependencies/output"

WORK="$ROOT/build/tests"
OBJ="$WORK/test-libmpv.o"
EXE="$WORK/test-libmpv"

mkdir -p "$WORK"

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig:$FFMPEG/lib/pkgconfig:$DEPS/lib/pkgconfig"

SWIFTC="$(xcrun --find swiftc)"
TOOLCHAIN="$(cd "$(dirname "$SWIFTC")/.." && pwd)"
SWIFT_LIB="$TOOLCHAIN/lib/swift/macosx"

{
    echo "===== STATIC LIBRARY ====="

    ls -lh "$PREFIX/lib/libmpv.a"

    test "$(lipo -archs "$PREFIX/lib/libmpv.a")" = "arm64"

    echo "ARM64: PASS"

    echo "===== PKG-CONFIG ====="

    pkg-config --modversion mpv
    pkg-config --static --libs mpv

    echo "===== SWIFT RUNTIME ====="

    echo "$SWIFT_LIB"

    echo "===== COMPILING API TEST ====="

    xcrun clang \
        -arch arm64 \
        -std=c11 \
        -Wall -Wextra -Werror \
        $(pkg-config --cflags mpv) \
        -c "$ROOT/tests/test-libmpv.c" \
        -o "$OBJ"

    echo "===== STATIC LINKING ====="

    xcrun clang \
        -arch arm64 \
        "$OBJ" \
        $(pkg-config --static --libs mpv) \
        -L"$SWIFT_LIB" \
        -Wl,-rpath,/usr/lib/swift \
        -liconv \
        -lobjc \
        -o "$EXE"

    echo "===== EXECUTABLE ====="

    ls -lh "$EXE"

    echo "===== API TEST ====="

    "$EXE"

    echo "===== DYNAMIC DEPENDENCIES ====="

    otool -L "$EXE"

    echo "===== DEPENDENCY AUDIT ====="

    otool -L "$EXE" | awk '
        NR > 1 &&
        $1 !~ /^\/usr\/lib\// &&
        $1 !~ /^\/System\/Library\// {
            print "Unexpected dependency:", $1
            bad=1
        }
        END {exit bad}
    '

    echo "===== Verification Complete ====="

} 2>&1 | tee "$ROOT/logs/mpv-verify.log"
