#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/output"
STAGE="$ROOT/build/theora-install$PREFIX"
WORK="$ROOT/build/tests"

mkdir -p "$WORK" "$ROOT/logs"

{
    echo "===== STATIC LIBRARIES ====="

    for name in libtheora libtheoraenc libtheoradec; do

        LIB="$STAGE/lib/$name.a"

        ls -lh "$LIB"
        file "$LIB"

        test "$(lipo -archs "$LIB")" = "arm64"

        echo "$name ARM64: PASS"

        echo "===== MACH-O PLATFORM ====="

        xcrun otool -l "$LIB" | awk '
            $1 == "platform" {
                count++
                if ($2 != "1" &&
                    tolower($2) != "macos")
                    bad=1
            }
            $1 == "cmd" &&
            $2 == "LC_VERSION_MIN_MACOSX" {
                count++
            }
            $1 == "cmd" &&
            $2 ~ /^LC_VERSION_MIN_/ &&
            $2 != "LC_VERSION_MIN_MACOSX" {
                bad=1
            }
            END {
                print "Platform records:", count+0
                if (count == 0 || bad)
                    exit 1
            }
        '

        echo "$name macOS platform: PASS"

    done

    echo "===== SPLIT LIBRARY LINKING ====="

    xcrun clang \
        -arch arm64 \
        -std=c11 \
        -Wall -Wextra -Werror \
        -I"$STAGE/include" \
        -I"$PREFIX/include" \
        "$ROOT/tests/test-theora.c" \
        "$STAGE/lib/libtheoraenc.a" \
        "$STAGE/lib/libtheoradec.a" \
        "$PREFIX/lib/libogg.a" \
        -lm -pthread \
        -o "$WORK/test-theora-split"

    "$WORK/test-theora-split"

    echo "===== LEGACY COMBINED LIBRARY LINKING ====="

    xcrun clang \
        -arch arm64 \
        -std=c11 \
        -Wall -Wextra -Werror \
        -I"$STAGE/include" \
        -I"$PREFIX/include" \
        "$ROOT/tests/test-theora.c" \
        "$STAGE/lib/libtheora.a" \
        "$PREFIX/lib/libogg.a" \
        -lm -pthread \
        -o "$WORK/test-theora-combined"

    "$WORK/test-theora-combined"

    echo "===== DYNAMIC DEPENDENCIES ====="

    for exe in \
        "$WORK/test-theora-split" \
        "$WORK/test-theora-combined"; do

        otool -L "$exe"

        otool -L "$exe" | awk '
            NR > 1 &&
            $1 !~ /^\/usr\/lib\// &&
            $1 !~ /^\/System\/Library\// {
                print "Unexpected dependency:", $1
                bad=1
            }
            END {exit bad}
        '

    done

    echo "===== INSTALLING VERIFIED LIBRARIES ====="

    mkdir -p "$PREFIX/lib" "$PREFIX/include"

    for name in libtheora libtheoraenc libtheoradec; do

        cp "$STAGE/lib/$name.a" "$PREFIX/lib/"

    done

    cp -R "$STAGE/include/." "$PREFIX/include/"

    if [ -d "$STAGE/lib/pkgconfig" ]; then
        mkdir -p "$PREFIX/lib/pkgconfig"

        cp -R "$STAGE/lib/pkgconfig/." \
              "$PREFIX/lib/pkgconfig/"
    fi

    echo "===== PKG-CONFIG ====="

    export PKG_CONFIG_PATH=""
    export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

    for package in theora theoraenc theoradec; do

        pkg-config --modversion "$package"
        pkg-config --static --libs "$package"

    done

    echo "===== WARNINGS ====="

    grep -in 'warning:' \
        "$ROOT/logs/theora-build.log" || true

    echo "===== UPDATING ARCHIVE REGISTRY ====="

    python3 - "$ROOT" <<'PY'
from pathlib import Path
import re
import subprocess
import sys

root = Path(sys.argv[1])
p = root.parent / "dep-versions.env"
s = p.read_text()

names = [
    "libtheora.a",
    "libtheoraenc.a",
    "libtheoradec.a",
]

for name in names:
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

for name in names:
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

} 2>&1 | tee "$ROOT/logs/theora-verify.log"
