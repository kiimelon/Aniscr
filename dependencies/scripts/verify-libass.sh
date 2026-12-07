#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"
ROOT="$(cd "$(dirname "$0")" && pwd)"
exec bash "$ROOT/verify-library.sh" \
    libass \
    libass.a \
    libunibreak.a \
    libharfbuzz.a \
    libfribidi.a \
    libfreetype.a \
    -framework ApplicationServices \
    -framework CoreFoundation \
    -liconv -lbz2 -Wl,-weak-lhvf -lz -lm -lc++
