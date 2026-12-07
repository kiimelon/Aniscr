#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

SRC="$ROOT/source/x265-${X265_VERSION}"
BUILD="$ROOT/build/x265-${X265_VERSION}"
PREFIX="$ROOT/output"
STAGE="$ROOT/build/x265-install"
LOG="$ROOT/logs/x265-build.log"

mkdir -p "$BUILD" "$STAGE" "$PREFIX" "$ROOT/logs"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
unset LIBRARY_PATH

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

JOBS="$(sysctl -n hw.logicalcpu)"

COMMON=(
    -G Ninja
    -DCMAKE_BUILD_TYPE=Release
    -DCMAKE_INSTALL_PREFIX="$PREFIX"
    -DCMAKE_INSTALL_LIBDIR=lib
    -DCMAKE_OSX_ARCHITECTURES=arm64
    -DCMAKE_OSX_SYSROOT="$SDKROOT"
    -DCMAKE_OSX_DEPLOYMENT_TARGET=$ANISCR_DEPLOYMENT_TARGET
    -DCMAKE_POSITION_INDEPENDENT_CODE=ON
    -DENABLE_SHARED=OFF
    -DENABLE_CLI=OFF
    -DENABLE_ASSEMBLY=ON
)

{
    echo "===== x265 ${X265_VERSION} ====="

    echo "===== SOURCE INTEGRITY ====="

    test "$(git -C "$SRC" rev-parse HEAD)" = "$X265_COMMIT"
    test -z "$(git -C "$SRC" status --porcelain)"

    echo "Source integrity: PASS"

    echo "===== BUILDING 12-BIT ====="

    cmake \
        -S "$SRC/source" \
        -B "$BUILD/12bit" \
        "${COMMON[@]}" \
        -DHIGH_BIT_DEPTH=ON \
        -DMAIN12=ON \
        -DEXPORT_C_API=OFF

    cmake --build "$BUILD/12bit" --parallel "$JOBS"

    test -f "$BUILD/12bit/libx265.a"

    echo "===== BUILDING 10-BIT ====="

    cmake \
        -S "$SRC/source" \
        -B "$BUILD/10bit" \
        "${COMMON[@]}" \
        -DHIGH_BIT_DEPTH=ON \
        -DMAIN12=OFF \
        -DEXPORT_C_API=OFF

    cmake --build "$BUILD/10bit" --parallel "$JOBS"

    test -f "$BUILD/10bit/libx265.a"

    echo "===== BUILDING 8-BIT ====="

    mkdir -p "$BUILD/8bit"

    cp "$BUILD/10bit/libx265.a" \
       "$BUILD/8bit/libx265_main10.a"

    cp "$BUILD/12bit/libx265.a" \
       "$BUILD/8bit/libx265_main12.a"

    cmake \
        -S "$SRC/source" \
        -B "$BUILD/8bit" \
        "${COMMON[@]}" \
        -DHIGH_BIT_DEPTH=OFF \
        -DMAIN12=OFF \
        -DEXPORT_C_API=ON \
        -DLINKED_10BIT=ON \
        -DLINKED_12BIT=ON \
        "-DEXTRA_LIB=x265_main10.a;x265_main12.a" \
        "-DEXTRA_LINK_FLAGS=-L$BUILD/8bit"

    cmake --build "$BUILD/8bit" --parallel "$JOBS"

    test -f "$BUILD/8bit/libx265.a"

    echo "===== INTERMEDIATE ARCHIVES ====="

    for depth in 8 10 12; do
        LIB="$BUILD/${depth}bit/libx265.a"

        ls -lh "$LIB"
        test "$(lipo -archs "$LIB")" = "arm64"

        echo "${depth}-bit ARM64: PASS"
    done

    echo "===== MERGING MULTILIB ====="

    mkdir -p "$BUILD/combined"

    xcrun libtool -static \
        -o "$BUILD/combined/libx265.a" \
        "$BUILD/8bit/libx265.a" \
        "$BUILD/10bit/libx265.a" \
        "$BUILD/12bit/libx265.a"

    xcrun ranlib "$BUILD/combined/libx265.a"

    echo "===== STAGED INSTALLATION ====="

    DESTDIR="$STAGE" cmake --install "$BUILD/8bit"

    cp "$BUILD/combined/libx265.a" \
       "$STAGE$PREFIX/lib/libx265.a"

    LIB="$STAGE$PREFIX/lib/libx265.a"

    ls -lh "$LIB"

    test "$(lipo -archs "$LIB")" = "arm64"

    echo "Combined ARM64 archive: PASS"

    echo "===== BUILD CONFIGURATION ====="

    for depth in 8 10 12; do
        echo "--- ${depth}-bit ---"

        grep -E \
            '^(HIGH_BIT_DEPTH|MAIN12|EXPORT_C_API|LINKED_10BIT|LINKED_12BIT|ENABLE_ASSEMBLY|ENABLE_SHARED|ENABLE_CLI):' \
            "$BUILD/${depth}bit/CMakeCache.txt"
    done

    echo "===== SOURCE STATUS ====="

    test -z "$(git -C "$SRC" status --porcelain)"

    echo "Upstream source unchanged: PASS"

    echo "===== BUILD COMPLETE ====="

} 2>&1 | tee "$LOG"
