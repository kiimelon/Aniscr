#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/../dep-versions.env"

REPO="$ROOT/source/dovi_tool-${DOVI_TOOL_VERSION}"
SRC="$REPO/dolby_vision"
BUILD="$ROOT/build/libdovi-${LIBDOVI_VERSION}"
PREFIX="$ROOT/output"
LOG="$ROOT/logs/libdovi-build.log"

mkdir -p "$BUILD" "$PREFIX" "$ROOT/logs"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

unset RUSTFLAGS CARGO_ENCODED_RUSTFLAGS

cd "$SRC"

{
    echo "===== libdovi ${LIBDOVI_VERSION} ====="

    test "$(git -C "$REPO" rev-parse HEAD)" \
        = "$DOVI_TOOL_COMMIT"

    rustc --version
    cargo --version

    cargo cinstall \
        --release \
        --locked \
        --target aarch64-apple-darwin \
        --target-dir "$BUILD" \
        --prefix "$PREFIX" \
        --libdir lib \
        --library-type staticlib \
        --prefer-dynamic false \
        --features capi

    echo "===== Build Complete ====="

} 2>&1 | tee "$LOG"
