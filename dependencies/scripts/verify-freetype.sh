#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
exec bash "$ROOT/verify-library.sh" \
    freetype \
    libfreetype.a \
    -lbz2 -lhvf -lm
