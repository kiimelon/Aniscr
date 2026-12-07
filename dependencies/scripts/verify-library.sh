#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/output"
WORK="$ROOT/build/tests"

NAME="${1:?Missing library name}"
shift

EXE="$WORK/test-$NAME"

mkdir -p "$WORK" "$ROOT/logs"

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

{
    echo "===== $NAME STATIC VERIFICATION ====="

    LIBS=()
    FLAGS=()

    for arg in "$@"; do
        case "$arg" in
            *.a)
                path="$PREFIX/lib/$arg"

                test -f "$path"
                test "$(lipo -archs "$path")" = "arm64"

                echo "$arg: ARM64 PASS"

                LIBS+=("$path")
                ;;
            *)
                FLAGS+=("$arg")
                ;;
        esac
    done

    echo "===== STATIC LINKING ====="

    INCLUDES=()

    for dir in \
        "$PREFIX/include" \
        "$PREFIX/include/freetype2" \
        "$PREFIX/include/fribidi" \
        "$PREFIX/include/harfbuzz" \
        "$PREFIX/include/ass"
    do
        INCLUDES+=("-I$dir")
    done

    xcrun clang \
        -arch arm64 \
        "${INCLUDES[@]}" \
        "$ROOT/tests/test-$NAME.c" \
        "${LIBS[@]}" \
        ${FLAGS[@]+"${FLAGS[@]}"} \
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

} 2>&1 | tee "$ROOT/logs/$NAME-verify.log"
