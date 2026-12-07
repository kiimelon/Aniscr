#!/usr/bin/env bash

# Aniscr - FFmpeg ARM Silicon Build Environment

set -euo pipefail

# Project directories
export PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

export SOURCE_DIR="${PROJECT_ROOT}/source"
export BUILD_DIR="${PROJECT_ROOT}/build"
export LOCAL_DIR="${PROJECT_ROOT}/local"
export LOG_DIR="${PROJECT_ROOT}/logs"
export OUTPUT_DIR="${PROJECT_ROOT}/output"
export SCRIPTS_DIR="${PROJECT_ROOT}/scripts"

# FFmpeg version
export FFMPEG_VERSION="9.1"
export FFMPEG_SOURCE_DIR="${SOURCE_DIR}/ffmpeg-${FFMPEG_VERSION}"

# Architecture
export ARCH="arm64"

if [[ "$(uname -m)" != "${ARCH}" ]]; then
    echo "ERROR: Native Apple Silicon environment required."
    exit 1
fi

# Apple toolchain
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export AR="$(xcrun --find ar)"
export RANLIB="$(xcrun --find ranlib)"
export NM="$(xcrun --find nm)"
export STRIP="$(xcrun --find strip)"

export METAL="$(xcrun --sdk macosx --find metal)"
export METALLIB="$(xcrun --sdk macosx --find metallib)"

# Parallel build jobs
export JOBS="$(sysctl -n hw.logicalcpu)"

# Compiler flags
export CFLAGS="-O3 -arch ${ARCH} -isysroot ${SDKROOT} -fPIC"
export CXXFLAGS="${CFLAGS}"
export CPPFLAGS="-I${LOCAL_DIR}/include"

# Linker flags
export LDFLAGS="-arch ${ARCH} -isysroot ${SDKROOT} -L${LOCAL_DIR}/lib"

# Isolated dependency discovery
export PKG_CONFIG="$(command -v pkg-config)"
export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="${LOCAL_DIR}/lib/pkgconfig:${LOCAL_DIR}/share/pkgconfig"

export CMAKE_PREFIX_PATH="${LOCAL_DIR}"

# Local tools
export PATH="${LOCAL_DIR}/bin:${PATH}"

# Ensure build directories exist
mkdir -p \
    "${SOURCE_DIR}" \
    "${BUILD_DIR}" \
    "${LOCAL_DIR}" \
    "${LOG_DIR}" \
    "${OUTPUT_DIR}"
