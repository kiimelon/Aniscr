#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

PREFIX="$ROOT/output"
STAGE="$ROOT/build/vvdec-install$PREFIX"

mkdir -p "$PREFIX/lib/pkgconfig"
mkdir -p "$STAGE/lib/pkgconfig"

PC="$STAGE/lib/pkgconfig/libvvdec.pc"

if [ ! -f "$PC" ]; then

    cat > "$PC" <<PCFILE
prefix=$PREFIX
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: libvvdec
Description: Fraunhofer HHI VVC decoder
Version: $VVDEC_VERSION
Libs: -L\${libdir} -lvvdec
Libs.private: -lc++ -lm -pthread
Cflags: -I\${includedir}
PCFILE

    echo "Static pkg-config metadata created"

else

    echo "Upstream libvvdec.pc found"

fi

cp "$PC" "$PREFIX/lib/pkgconfig/libvvdec.pc"

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

test "$(pkg-config --modversion libvvdec)" = "$VVDEC_VERSION"

pkg-config --static --cflags --libs libvvdec

echo "===== PKG-CONFIG: PASS ====="
