#!/usr/bin/env bash

ANISCR_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

source "$ANISCR_ROOT/dep-versions.env"

export MACOSX_DEPLOYMENT_TARGET="$ANISCR_DEPLOYMENT_TARGET"

export ANISCR_TARGET_ARCH
export ANISCR_CPU_BASELINE
export ANISCR_BUILD_CONFIGURATION

export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"

export ANISCR_COMMON_CFLAGS="-arch $ANISCR_TARGET_ARCH -mcpu=$ANISCR_CPU_BASELINE -isysroot $SDKROOT -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET"

export ANISCR_COMMON_LDFLAGS="-arch $ANISCR_TARGET_ARCH -isysroot $SDKROOT -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET"

export ANISCR_SWIFT_TARGET="${ANISCR_TARGET_ARCH}-apple-macosx${MACOSX_DEPLOYMENT_TARGET}"

export ANISCR_HVF_LDFLAGS="-Wl,-weak-lhvf"
