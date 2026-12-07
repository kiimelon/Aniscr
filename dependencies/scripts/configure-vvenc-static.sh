#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

PREFIX="$ROOT/output"
STAGE="$ROOT/build/vvenc-install$PREFIX"

mkdir -p "$STAGE/lib/pkgconfig"
mkdir -p "$PREFIX/lib/pkgconfig"

PC="$STAGE/lib/pkgconfig/libvvenc.pc"

if [ ! -f "$PC" ]; then

    cat > "$PC" <<PCFILE
prefix=$PREFIX
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: libvvenc
Description: Fraunhofer HHI VVC encoder
Version: $VVENC_VERSION
Libs: -L\${libdir} -lvvenc
Libs.private: -lc++ -lm -pthread
Cflags: -I\${includedir}
PCFILE

    echo "Static pkg-config metadata created"

else

    echo "Upstream libvvenc.pc found"

fi

cp "$PC" "$PREFIX/lib/pkgconfig/libvvenc.pc"

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

test "$(pkg-config --modversion libvvenc)" = "$VVENC_VERSION"

pkg-config --static --cflags --libs libvvenc

echo "===== PKG-CONFIG: PASS ====="
