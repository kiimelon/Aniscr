#!/usr/bin/env bash

set -euo pipefail

FF="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(cd "$FF/.." && pwd)"

source "$ROOT/scripts/build-policy.sh"

PREFIX="$ROOT/dependencies/output"
SOURCE="$FF/source/ffmpeg-9.1"
BUILD="$FF/build/integrated-macos12"
STAGE="$FF/build/integrated-install"
OUTPUT="$FF/output"

JOBS="$(sysctl -n hw.logicalcpu)"

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
unset LIBRARY_PATH
unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS

mkdir -p "$BUILD" "$STAGE" "$FF/logs"

cd "$BUILD"

echo "===== CONFIGURE FFMPEG 9.1 ====="

"$SOURCE/configure" \
    --prefix="$OUTPUT" \
    --arch=arm64 \
    --cpu=apple-m1 \
    --target-os=darwin \
    --cc="$FF/scripts/clang-static" \
    --cxx="$FF/scripts/clangxx-static" \
    --sysroot="$SDKROOT" \
    --extra-cflags="$ANISCR_COMMON_CFLAGS -I$PREFIX/include" \
    --extra-cxxflags="$ANISCR_COMMON_CFLAGS -I$PREFIX/include" \
    --extra-ldflags="$ANISCR_COMMON_LDFLAGS -L$PREFIX/lib" \
    --extra-libs="-lc++ -liconv" \
    --pkg-config-flags="--static" \
    --enable-static \
    --disable-shared \
    --enable-pic \
    --disable-autodetect \
    --disable-debug \
    --disable-doc \
    --disable-avdevice \
    --disable-ffplay \
    --enable-ffmpeg \
    --enable-ffprobe \
    --enable-gpl \
    --enable-version3 \
    --disable-nonfree \
    --enable-network \
    --enable-openssl \
    --disable-securetransport \
    --enable-libssh \
    --enable-libzmq \
    --enable-libxml2 \
    --enable-libbluray \
    --enable-zlib \
    --enable-bzlib \
    --enable-lzma \
    --enable-iconv \
    --enable-libsnappy \
    --enable-videotoolbox \
    --enable-audiotoolbox \
    --enable-metal \
    --enable-vulkan \
    --enable-vulkan-static \
    --enable-libplacebo \
    --enable-libaom \
    --enable-libdav1d \
    --enable-libsvtav1 \
    --enable-libx264 \
    --enable-libx265 \
    --enable-libopenh264 \
    --enable-libvpx \
    --enable-libvvenc \
    --enable-libtheora \
    --enable-libopus \
    --enable-libvorbis \
    --enable-libmp3lame \
    --enable-libtwolame \
    --enable-libspeex \
    --enable-libsoxr \
    --enable-libbs2b \
    --enable-librubberband \
    --enable-libass \
    --enable-libaribcaption \
    --enable-libfontconfig \
    --enable-libfreetype \
    --enable-libfribidi \
    --enable-libharfbuzz \
    --enable-libwebp \
    --enable-libjxl \
    --enable-libopenjpeg \
    --enable-libzimg

printf '\n===== CONFIGURED EXTERNAL FEATURES =====\n'

grep -E \
    '^#define CONFIG_(LIB|OPENSSL|VULKAN|METAL|ZLIB|BZLIB|LZMA).* 1$' \
    config.h

printf '\n===== BUILD FFMPEG =====\n'

make -j"$JOBS"

printf '\n===== STAGED INSTALL =====\n'

make DESTDIR="$STAGE" install

printf '\n===== FFMPEG BUILD COMPLETE =====\n'
