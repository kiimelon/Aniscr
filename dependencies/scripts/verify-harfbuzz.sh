#!/usr/bin/env bash
set -euo pipefail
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
    -lz -lbz2 -lhvf -lm -lc++
