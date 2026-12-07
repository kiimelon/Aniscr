#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"
ROOT="$(cd "$(dirname "$0")" && pwd)"
exec bash "$ROOT/verify-library.sh" \
    harfbuzz \
    libharfbuzz-vector.a \
    libharfbuzz-gpu.a \
    libharfbuzz-raster.a \
    libharfbuzz-subset.a \
    libharfbuzz.a \
    libfreetype.a \
    -framework ApplicationServices \
    -lz -lbz2 -Wl,-weak-lhvf -lm -lc++
