#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/aom-${AOM_VERSION}"
BUILD="$ROOT/build/aom-${AOM_VERSION}"
PREFIX="$ROOT/output"
STAGE="$ROOT/build/aom-install"
LOG="$ROOT/logs/aom-build.log"

mkdir -p "$BUILD" "$PREFIX" "$STAGE" "$ROOT/logs"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
unset LIBRARY_PATH

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

{
    echo "===== libaom ${AOM_VERSION} ====="

    echo "===== SOURCE INTEGRITY ====="

    test "$(git -C "$SRC" rev-parse HEAD)" = "$AOM_COMMIT"
    test -z "$(git -C "$SRC" status --porcelain --untracked-files=no)"

    echo "Source commit: PASS"

    echo "===== CONFIGURING ====="

    cmake \
        -S "$SRC" \
        -B "$BUILD" \
        -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_OSX_ARCHITECTURES=arm64 \
        -DCMAKE_OSX_SYSROOT="$SDKROOT" \
        -DCMAKE_OSX_DEPLOYMENT_TARGET=$ANISCR_DEPLOYMENT_TARGET \
        -DBUILD_SHARED_LIBS=OFF \
        -DENABLE_APPS=OFF \
        -DENABLE_TESTS=OFF \
        -DENABLE_TESTDATA=OFF \
        -DENABLE_EXAMPLES=OFF \
        -DENABLE_TOOLS=OFF \
        -DENABLE_DOCS=OFF \
        -DCONFIG_AV1_ENCODER=1 \
        -DCONFIG_AV1_DECODER=1 \
        -DCONFIG_PIC=1

    echo "===== BUILDING ====="

    cmake --build "$BUILD" \
        --parallel "$(sysctl -n hw.logicalcpu)"

    echo "===== STAGED INSTALLATION ====="

    DESTDIR="$STAGE" cmake --install "$BUILD"

    LIB="$STAGE$PREFIX/lib/libaom.a"

    test -f "$LIB"
    test "$(lipo -archs "$LIB")" = "arm64"

    ls -lh "$LIB"

    echo "ARM64: PASS"

    echo "===== CODEC FEATURES ====="

    find "$BUILD" -name aom_config.h \
        -exec grep -E \
        '^#define (CONFIG_AV1_ENCODER|CONFIG_AV1_DECODER|CONFIG_AV1_HIGHBITDEPTH|CONFIG_RUNTIME_CPU_DETECT|HAVE_NEON|HAVE_SVE|HAVE_SVE2) ' \
        {} \;

    echo "===== BUILD COMPLETE ====="

} 2>&1 | tee "$LOG"
