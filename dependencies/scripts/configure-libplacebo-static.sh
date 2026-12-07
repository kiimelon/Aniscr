#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PREFIX="$ROOT/output"
PC="$PREFIX/lib/pkgconfig/libplacebo.pc"
WORK="$ROOT/build/libplacebo-static-integration"
OBJ="$WORK/test.o"
EXE="$WORK/test-libplacebo-pkgconfig"

mkdir -p "$WORK"

echo "===== PREPARING STATIC LINK CONFIGURATION ====="

python3 - "$PC" "$WORK/libplacebo.pc" <<'PY'
from pathlib import Path
import sys

source = Path(sys.argv[1])
target = Path(sys.argv[2])

lines = source.read_text().splitlines()

found = False

for i, line in enumerate(lines):
    if line.startswith("Libs:"):
        found = True
        lines[i] = (
            "Libs: -L${libdir} -lplacebo "
            "-lglslang "
            "-lglslang-default-resource-limits "
            "-lSPIRV-Tools-opt "
            "-lSPIRV-Tools "
            "-lxxhash "
            "-framework OpenGL "
            "-lm -ldl"
        )

assert found, "Libs field not found"

target.write_text("\n".join(lines) + "\n")

print("Static metadata: PASS")
PY

export PKG_CONFIG_PATH="$WORK"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

echo "===== PKG-CONFIG STATIC FLAGS ====="

pkg-config --static --libs libplacebo

echo "===== COMPILING ====="

xcrun clang \
    -arch arm64 \
    -std=c11 \
    $(pkg-config --static --cflags libplacebo) \
    -c tests/test-libplacebo-vulkan.c \
    -o "$OBJ"

echo "===== STATIC LINKING ====="

xcrun clang \
    -arch arm64 \
    "$OBJ" \
    $(pkg-config --static --libs libplacebo) \
    -o "$EXE"

echo "===== GPU TEST ====="

"$EXE" > "$WORK/gpu-test.log" 2>&1 || {
    cat "$WORK/gpu-test.log"
    exit 1
}

grep -E 'PASS|FAIL|Pixel RGBA' "$WORK/gpu-test.log"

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

echo "===== INSTALLING VERIFIED METADATA ====="

if [ ! -f "$WORK/libplacebo.pc.original" ]; then
    cp "$PC" "$WORK/libplacebo.pc.original"
fi

cp "$WORK/libplacebo.pc" "$PC"

export PKG_CONFIG_PATH=""

echo "===== FINAL LINK FLAGS ====="

pkg-config --static --libs libplacebo

echo "===== RESULT: PASS ====="
