#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/openh264-${OPENH264_VERSION}"
BUILD="$ROOT/build/openh264-${OPENH264_VERSION}"
PREFIX="$ROOT/output"
STAGE="$ROOT/build/openh264-install"
LOG="$ROOT/logs/openh264-build.log"

mkdir -p "$BUILD" "$PREFIX" "$STAGE" "$ROOT/logs"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

export CFLAGS="-arch arm64 -mcpu=$ANISCR_CPU_BASELINE -isysroot $SDKROOT"
export CXXFLAGS="$CFLAGS"
export LDFLAGS="$CFLAGS"

unset CPPFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
unset LIBRARY_PATH

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

{
    echo "===== OpenH264 ${OPENH264_VERSION} ====="

    echo "===== SOURCE INTEGRITY ====="

    test "$(git -C "$SRC" rev-parse HEAD)" = "$OPENH264_COMMIT"
    test -z "$(git -C "$SRC" status --porcelain)"

    echo "Source integrity: PASS"

    echo "===== CONFIGURING ====="

    SETUP_ARGS=()
    FEATURE_ARGS=()

    if [ -f "$BUILD/meson-private/coredata.dat" ]; then
        SETUP_ARGS+=(--reconfigure)
    fi

    # Detect optional test/tool switches from the actual source.
    while IFS= read -r option; do
        FEATURE_ARGS+=("$option")
    done < <(
        python3 - "$SRC" <<'PY'
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])

for filename in ("meson_options.txt", "meson.options"):
    p = root / filename

    if not p.is_file():
        continue

    text = p.read_text()

    for m in re.finditer(
        r"option\s*\(\s*['\"]([^'\"]+)['\"](.*?)\)",
        text, re.S
    ):
        name, body = m.groups()

        if name not in (
            "tests", "test", "tools",
            "examples", "docs", "cli"
        ):
            continue

        if re.search(
            r"type\s*:\s*['\"]boolean['\"]", body
        ):
            print(f"-D{name}=false")

        elif re.search(
            r"type\s*:\s*['\"]feature['\"]", body
        ):
            print(f"-D{name}=disabled")
PY
    )

    meson setup \
        ${SETUP_ARGS[@]+"${SETUP_ARGS[@]}"} \
        "$BUILD" "$SRC" \
        --prefix="$PREFIX" \
        --libdir=lib \
        --default-library=static \
        --buildtype=release \
        --wrap-mode=nofallback \
        -Dprefer_static=true \
        ${FEATURE_ARGS[@]+"${FEATURE_ARGS[@]}"}

    echo "===== BUILDING ====="

    meson compile -C "$BUILD"

    echo "===== STAGED INSTALLATION ====="

    DESTDIR="$STAGE" meson install -C "$BUILD"

    LIB="$STAGE$PREFIX/lib/libopenh264.a"

    test -f "$LIB"
    test "$(lipo -archs "$LIB")" = "arm64"

    ls -lh "$LIB"

    echo "ARM64: PASS"

    echo "===== NATIVE ASSEMBLY OBJECTS ====="

    xcrun ar -t "$LIB" | grep -Ei 'neon|aarch64|arm64' || true

    echo "===== SOURCE STATUS ====="

    test -z "$(git -C "$SRC" status --porcelain)"

    echo "Upstream source unchanged: PASS"

    echo "===== BUILD COMPLETE ====="

} 2>&1 | tee "$LOG"
