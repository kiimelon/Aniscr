#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/output"
STAGE="$ROOT/build/vvenc-install$PREFIX"
WORK="$ROOT/build/tests"

LIB="$STAGE/lib/libvvenc.a"
EXE="$WORK/test-vvenc"

mkdir -p "$WORK" "$ROOT/logs"

{
    echo "===== STATIC LIBRARY ====="

    ls -lh "$LIB"
    file "$LIB"

    test "$(lipo -archs "$LIB")" = "arm64"

    echo "ARM64: PASS"

    echo "===== MACH-O PLATFORM ====="

    xcrun otool -l "$LIB" | awk '
        $1 == "platform" {
            count++
            if ($2 != "1" && tolower($2) != "macos") {
                print "Unexpected platform:", $2
                bad=1
            }
        }
        $1 == "cmd" && $2 == "LC_VERSION_MIN_MACOSX" {
            count++
        }
        $1 == "cmd" && $2 ~ /^LC_VERSION_MIN_/ &&
        $2 != "LC_VERSION_MIN_MACOSX" {
            print "Unexpected platform command:", $2
            bad=1
        }
        END {
            print "Platform records:", count+0
            if (count == 0 || bad)
                exit 1
        }
    '

    echo "macOS platform: PASS"

    echo "===== STATIC LINKING ====="

    xcrun clang \
        -arch arm64 \
        -std=c11 \
        -Wall -Wextra -Werror \
        -I"$STAGE/include" \
        -I"$PREFIX/include" \
        "$ROOT/tests/test-vvenc.c" \
        "$LIB" \
        "$PREFIX/lib/libvvdec.a" \
        -lc++ -lm -pthread \
        -o "$EXE"

    echo "===== VVC JOINT ENCODE/DECODE TEST ====="

    "$EXE"

    echo "===== DYNAMIC DEPENDENCIES ====="

    otool -L "$EXE"

    otool -L "$EXE" | awk '
        NR > 1 &&
        index($1, "/usr/lib/") != 1 &&
        index($1, "/System/Library/") != 1 {
            print "Unexpected dependency:", $1
            bad=1
        }
        END {exit bad}
    '

    echo "===== INSTALLING VERIFIED LIBRARY ====="

    mkdir -p "$PREFIX/lib" "$PREFIX/include"

    cp "$LIB" "$PREFIX/lib/"
    cp -R "$STAGE/include/." "$PREFIX/include/"

    if [ -d "$STAGE/lib/pkgconfig" ]; then
        mkdir -p "$PREFIX/lib/pkgconfig"
        cp -R "$STAGE/lib/pkgconfig/." \
              "$PREFIX/lib/pkgconfig/"
    fi

    bash "$ROOT/scripts/configure-vvenc-static.sh"

    echo "===== PKG-CONFIG ====="

    export PKG_CONFIG_PATH=""
    export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

    pkg-config --modversion libvvenc
    pkg-config --static --libs libvvenc

    echo "===== PKG-CONFIG JOINT LINK TEST ====="

    xcrun clang \
        -arch arm64 \
        -std=c11 \
        $(pkg-config --cflags libvvenc libvvdec) \
        "$ROOT/tests/test-vvenc.c" \
        $(pkg-config --static --libs libvvenc libvvdec) \
        -o "$WORK/test-vvenc-pkgconfig"

    "$WORK/test-vvenc-pkgconfig"

    otool -L "$WORK/test-vvenc-pkgconfig" | awk '
        NR > 1 &&
        index($1, "/usr/lib/") != 1 &&
        index($1, "/System/Library/") != 1 {
            print "Unexpected dependency:", $1
            bad=1
        }
        END {exit bad}
    '

    echo "===== WARNINGS ====="

    grep -in 'warning:' \
        "$ROOT/logs/vvenc-build.log" || true

    echo "===== UPDATING ARCHIVE REGISTRY ====="

    python3 - "$ROOT" <<'PY'
from pathlib import Path
import re
import subprocess
import sys

root = Path(sys.argv[1])
p = root.parent / "dep-versions.env"
s = p.read_text()

name = "libvvenc.a"
archive = root / "output/lib" / name

assert archive.is_file()
assert not archive.is_symlink()

assert subprocess.check_output(
    ["xcrun", "lipo", "-archs", str(archive)],
    text=True
).strip() == "arm64"

pattern = r'(^BATCH_03_ARCHIVES=")([^"]*)(")'
m = re.search(pattern, s, flags=re.M)

assert m

libs = m.group(2).split()

if name not in libs:
    libs.append(name)

s = re.sub(
    pattern,
    lambda m: m.group(1)
        + "\n" + "\n".join(libs)
        + "\n" + m.group(3),
    s,
    count=1,
    flags=re.M
)

all_libs = []

for batch, body in re.findall(
    r'^BATCH_(\d+)_ARCHIVES="([^"]*)"',
    s, flags=re.M
):
    entries = body.split()
    all_libs.extend(entries)

    key = f"BATCH_{batch}_ARCHIVE_COUNT"

    s, n = re.subn(
        rf'^{key}=\d+$',
        f"{key}={len(entries)}",
        s, flags=re.M
    )

    assert n == 1

assert len(all_libs) == len(set(all_libs))

stubs = int(re.search(
    r'^COMPATIBILITY_STUB_COUNT=(\d+)$',
    s, flags=re.M
).group(1))

for key, count in {
    "VERIFIED_ARCHIVE_COUNT": len(all_libs),
    "SUBSTANTIVE_ARCHIVE_COUNT": len(all_libs)-stubs,
}.items():
    s, n = re.subn(
        rf'^{key}=\d+$',
        f"{key}={count}",
        s, flags=re.M
    )
    assert n == 1

p.write_text(s)

print(f"Batch 03 archives: {len(libs)}")
print(f"Total verified archives: {len(all_libs)}")
print(f"Substantive archives: {len(all_libs)-stubs}")
print("dep-versions.env updated: PASS")
PY

    bash -n "$ROOT/../dep-versions.env"

    echo "===== RESULT: PASS ====="

} 2>&1 | tee "$ROOT/logs/vvenc-verify.log"
