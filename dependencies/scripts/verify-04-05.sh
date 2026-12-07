#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/output"
LIB="$PREFIX/lib"

TESTS="$ROOT/tests"
BUILD="$ROOT/build/verify-04-05"

mkdir -p "$BUILD"

CC="$(xcrun --find clang)"
CXX="$(xcrun --find clang++)"
SDK="$(xcrun --sdk macosx --show-sdk-path)"

# Regression testing on the current host.
# This does not certify compatibility with older macOS versions.

TARGET="$(sw_vers -productVersion | cut -d. -f1,2)"

export MACOSX_DEPLOYMENT_TARGET="$TARGET"

COUNT=0

run_test() {
    local name="$1"
    shift

    local compiler="$CC"
    local standard="-std=c11"

    local source="$TESTS/test-$name.c"
    local exe="$BUILD/test-$name"

    if [ ! -f "$source" ]; then
        source="$TESTS/test-$name.cpp"
        compiler="$CXX"
        standard="-std=c++17"
    fi

    test -f "$source"

    printf '\n===== FUNCTIONAL REGRESSION: %s =====\n' "$name"

    "$compiler" \
        -arch arm64 \
        -isysroot "$SDK" \
        "-mmacosx-version-min=$TARGET" \
        "$standard" \
        -I"$PREFIX/include" \
        "$source" \
        "$@" \
        -o "$exe"

    test "$(lipo -archs "$exe")" = arm64

    "$exe"

    otool -L "$exe" | awk '
        NR>1 &&
        index($1,"/usr/lib/")!=1 &&
        index($1,"/System/Library/")!=1 {
            print "Unexpected dependency:",$1
            bad=1
        }
        END {exit bad}
    '

    COUNT=$((COUNT+1))

    echo "$name: PASS"
}

echo "===== BATCH 04 FUNCTIONAL REGRESSION ====="

run_test zimg \
    "$LIB/libzimg.a" \
    -lc++ -lm -pthread

run_test jpeg-turbo \
    "$LIB/libjpeg.a" \
    "$LIB/libturbojpeg.a" \
    -lm

run_test png \
    "$LIB/libpng16.a" \
    -lz -lm

run_test webp \
    "$LIB/libwebp.a" \
    "$LIB/libwebpdecoder.a" \
    "$LIB/libwebpdemux.a" \
    "$LIB/libwebpmux.a" \
    "$LIB/libsharpyuv.a" \
    -lm -pthread

run_test highway \
    "$LIB/libhwy.a" \
    "$LIB/libhwy_contrib.a" \
    -lm -pthread

OPENJPEG_HEADER="$(find "$PREFIX/include" \
    -name openjpeg.h | head -1)"

test -f "$OPENJPEG_HEADER"

run_test openjpeg \
    "-I$(dirname "$OPENJPEG_HEADER")" \
    "$LIB/libopenjp2.a" \
    -lm -pthread

run_test tiff \
    "$LIB/libtiff.a" \
    "$LIB/libtiffxx.a" \
    "$LIB/libjpeg.a" \
    "$LIB/libwebp.a" \
    "$LIB/libsharpyuv.a" \
    -lz -lc++ -lm -pthread

run_test heif \
    "$LIB/libheif.a" \
    "$LIB/libx265.a" \
    "$LIB/libaom.a" \
    "$LIB/libdav1d.a" \
    "$LIB/libSvtAv1Enc.a" \
    "$LIB/libjpeg.a" \
    "$LIB/libopenjp2.a" \
    "$LIB/libvvenc.a" \
    "$LIB/libvvdec.a" \
    "$LIB/libx264.a" \
    "$LIB/libopenh264.a" \
    "$LIB/libsharpyuv.a" \
    -lc++ -lz -lm -pthread

run_test yuv \
    "$LIB/libyuv.a" \
    "$LIB/libjpeg.a" \
    -lc++ -lm

run_test brotli \
    "$LIB/libbrotlienc.a" \
    "$LIB/libbrotlidec.a" \
    "$LIB/libbrotlicommon.a" \
    -lm

run_test jxl \
    "$LIB/libjxl.a" \
    "$LIB/libjxl_cms.a" \
    "$LIB/libjxl_threads.a" \
    "$LIB/libhwy.a" \
    "$LIB/libbrotlienc.a" \
    "$LIB/libbrotlidec.a" \
    "$LIB/libbrotlicommon.a" \
    "$LIB/liblcms2.a" \
    "$LIB/libjpeg.a" \
    -lc++ -lm -pthread

echo "===== BATCH 05 FUNCTIONAL REGRESSION ====="

run_test vorbis \
    "$LIB/libvorbis.a" \
    "$LIB/libvorbisenc.a" \
    "$LIB/libvorbisfile.a" \
    "$LIB/libogg.a" \
    -lm

run_test opus \
    "$LIB/libopus.a" \
    -lm

run_test flac \
    "$LIB/libFLAC.a" \
    "$LIB/libFLAC++.a" \
    "$LIB/libogg.a" \
    -lc++ -lm -pthread

"$CXX" \
    -arch arm64 \
    -isysroot "$SDK" \
    "-mmacosx-version-min=$TARGET" \
    -std=c++17 \
    -I"$PREFIX/include" \
    "$TESTS/test-flac.cpp" \
    "$LIB/libFLAC++.a" \
    "$LIB/libFLAC.a" \
    "$LIB/libogg.a" \
    -lm -pthread \
    -o "$BUILD/test-flac-cxx"

"$BUILD/test-flac-cxx"

test "$(lipo -archs "$BUILD/test-flac-cxx")" = arm64

otool -L "$BUILD/test-flac-cxx" | awk '
    NR>1 &&
    index($1,"/usr/lib/")!=1 &&
    index($1,"/System/Library/")!=1 {bad=1}
    END {exit bad}
'

COUNT=$((COUNT+1))

run_test lame \
    "$LIB/libmp3lame.a" \
    -lm

run_test twolame \
    "$LIB/libtwolame.a" \
    -lm

run_test soxr \
    "$LIB/libsoxr.a" \
    "$LIB/libsoxr-lsr.a" \
    -lm -pthread

run_test bs2b \
    "$LIB/libbs2b.a" \
    -lc++ -lm

run_test rubberband \
    "$LIB/librubberband.a" \
    -lc++ -lm -pthread

run_test speex \
    "$LIB/libspeex.a" \
    "$LIB/libogg.a" \
    -lm

echo
echo "===== BATCH 04-05 REGRESSION SUMMARY ====="
echo "Functional tests: $COUNT"
echo "Host deployment target: $TARGET"
echo "===== RESULT: PASS ====="
