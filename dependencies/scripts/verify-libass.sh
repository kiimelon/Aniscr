#!/usr/bin/env bash
set -euo pipefail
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
    -liconv -lbz2 -lhvf -lz -lm -lc++
