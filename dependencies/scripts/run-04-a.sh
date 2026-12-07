#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-policy.sh"
export CFLAGS="$ANISCR_COMMON_CFLAGS"
export CXXFLAGS="$ANISCR_COMMON_CFLAGS"
export LDFLAGS="$ANISCR_COMMON_LDFLAGS"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO="$(dirname "$ROOT")"

PREFIX="$ROOT/output"

mkdir -p "$ROOT"/{source,build,logs}
mkdir -p "$PREFIX"/{lib,include}

test "$(uname -m)" = arm64

export CC="$(xcrun --find clang)"
export CXX="$(xcrun --find clang++)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
export MACOSX_DEPLOYMENT_TARGET="$ANISCR_DEPLOYMENT_TARGET"

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
unset LIBRARY_PATH

JOBS="$(sysctl -n hw.logicalcpu)"

MODE="${1:-all}"

latest_tag() {
    git ls-remote --tags --refs "$1" |
    python3 -c '
import sys,re
pattern=sys.argv[1]
tags=[]
for line in sys.stdin:
    tag=line.split()[-1].split("/")[-1]
    if re.fullmatch(pattern,tag):
        version=re.search(r"\d+\.\d+\.\d+",tag).group()
        tags.append((tuple(map(int,version.split("."))),tag))
assert tags,"No stable release tag found"
print(max(tags)[1])
' "$2"
}

prepare() {
    local NAME="$1"
    local REPO_URL="$2"
    local TAG="$3"
    local KEY="$4"

    local COMMIT
    local VERSION
    local SAVED

    SAVED="$(python3 - "$REPO/dep-versions.env" "$KEY" <<'PY'
import re,sys
s=open(sys.argv[1]).read()
m=re.search(
    rf'^{sys.argv[2]}_TAG="([^"$]+)"$',
    s,re.M
)
print(m.group(1) if m else "")
PY
)"

    if [ -n "$SAVED" ]; then
        TAG="$SAVED"
    elif [ "$TAG" = auto-png ]; then
        TAG="$(latest_tag "$REPO_URL" 'v1\.6\.\d+')"
    elif [ "$TAG" = auto-hwy ]; then
        TAG="$(latest_tag "$REPO_URL" '\d+\.\d+\.\d+')"
    fi

    VERSION="$(echo "$TAG" |
        sed -E 's/^(release-|v)//')"

    COMMIT="$(git ls-remote "$REPO_URL" \
        "refs/tags/$TAG^{}" |
        awk 'NR==1 {print $1}')"

    if [ -z "$COMMIT" ]; then
        COMMIT="$(git ls-remote "$REPO_URL" \
            "refs/tags/$TAG" |
            awk 'NR==1 {print $1}')"
    fi

    test "${#COMMIT}" -eq 40

    python3 - "$REPO/dep-versions.env" \
        "$KEY" "$VERSION" "$TAG" \
        "$REPO_URL" "$COMMIT" <<'PY'
from pathlib import Path
import sys,re

path,key,version,tag,url,commit=sys.argv[1:]
p=Path(path)
s=p.read_text()

values={
    "VERSION":version,
    "TAG":tag,
    "REPO":url,
    "COMMIT":commit,
}

missing=[]

for k,v in values.items():
    var=f"{key}_{k}"
    pattern=rf'^{var}="([^"]*)"$'
    m=re.search(pattern,s,re.M)

    if m:
        old=m.group(1)

        if old and "$" not in old:
            assert old==v, f"Existing pin differs: {var}"

        s=re.sub(
            pattern,
            lambda _:f'{var}="{v}"',
            s,count=1,flags=re.M
        )
    else:
        missing.append(f'{var}="{v}"')

if missing:
    marker="# BEGIN STATIC ARCHIVE REGISTRY"
    assert marker in s

    s=s.replace(
        marker,
        f"\n# {key} (Batch 04)\n"
        +"\n".join(missing)+"\n\n"+marker,
        1
    )

p.write_text(s)
PY

    SRC="$ROOT/source/$NAME-$VERSION"
    BUILD="$ROOT/build/$NAME-$VERSION"
    STAGE="$ROOT/build/$NAME-install"

    if [ ! -d "$SRC/.git" ]; then
        git clone --depth 1 \
            --branch "$TAG" \
            --recursive "$REPO_URL" "$SRC"
    fi

    test "$(git -C "$SRC" rev-parse HEAD)" = "$COMMIT"
    test -z "$(git -C "$SRC" status --porcelain)"

    git -C "$SRC" submodule status --recursive

    if git -C "$SRC" submodule status --recursive |
        grep -E '^[-+U]'
    then
        echo "Submodule integrity failure"
        return 1
    fi

    mkdir -p "$BUILD" "$STAGE"

    echo "Version: $VERSION"
    echo "Commit: $COMMIT"
    echo "Source integrity: PASS"
}

cmake_build() {
    cmake -S "$SRC" -B "$BUILD" \
        -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_OSX_ARCHITECTURES=arm64 \
        -DCMAKE_OSX_SYSROOT="$SDKROOT" \
        -DCMAKE_OSX_DEPLOYMENT_TARGET=$ANISCR_DEPLOYMENT_TARGET \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
        -DBUILD_SHARED_LIBS=OFF \
        "$@"

    cmake --build "$BUILD" --parallel "$JOBS"

    DESTDIR="$STAGE" cmake --install "$BUILD"
}

register() {
    python3 - "$REPO/dep-versions.env" "$@" <<'PY'
from pathlib import Path
import re,sys

p=Path(sys.argv[1])
s=p.read_text()
names=sys.argv[2:]

pattern=r'^BATCH_04_ARCHIVES="([^"]*)"'
m=re.search(pattern,s,re.M)

entries=m.group(1).split() if m else []

for name in names:
    if name not in entries:
        entries.append(name)

block='BATCH_04_ARCHIVES="\n' + "\n".join(entries) + '\n"'

if m:
    s=re.sub(pattern,lambda _:block,s,count=1,flags=re.M)
else:
    marker="# END STATIC ARCHIVE REGISTRY"
    assert marker in s
    s=s.replace(marker,block+"\nBATCH_04_ARCHIVE_COUNT=0\n"+marker)

all_names=[]

for batch,body in re.findall(
    r'^BATCH_(\d+)_ARCHIVES="([^"]*)"',s,re.M
):
    libs=body.split()
    all_names.extend(libs)

    key=f"BATCH_{batch}_ARCHIVE_COUNT"

    s,n=re.subn(
        rf'^{key}=\d+$',
        f"{key}={len(libs)}",s,flags=re.M
    )
    assert n==1,key

assert len(all_names)==len(set(all_names))

stubs=int(re.search(
    r'^COMPATIBILITY_STUB_COUNT=(\d+)$',s,re.M
).group(1))

for key,count in {
    "VERIFIED_ARCHIVE_COUNT":len(all_names),
    "SUBSTANTIVE_ARCHIVE_COUNT":len(all_names)-stubs,
}.items():
    s,n=re.subn(
        rf'^{key}=\d+$',
        f"{key}={count}",s,flags=re.M
    )
    assert n==1,key

p.write_text(s)

print(f"Batch 04 archives: {len(entries)}")
print(f"Total verified archives: {len(all_names)}")
print("Registry update: PASS")
PY
}

verify_install() {
    local NAME="$1"
    shift

    local INST="$STAGE$PREFIX"
    local LIB
    local EXE="$BUILD/test-$NAME"

    local LIBS=()
    local NAMES=()

    echo "===== ARCHIVE VERIFICATION ====="

    if find "$INST" -name '*.dylib' | grep .; then
        echo "Unexpected shared library"
        return 1
    fi

    for LIB in "$INST"/lib/*.a; do
        test -f "$LIB"

        if [ -L "$LIB" ]; then
            continue
        fi

        test "$(lipo -archs "$LIB")" = arm64

        xcrun otool -l "$LIB" | awk '
            $1=="platform" {
                count++
                if ($2!="1" && $2!="macos") bad=1
            }
            $1=="cmd" && $2 ~ /^LC_VERSION_MIN_/ {
                count++
                if ($2!="LC_VERSION_MIN_MACOSX") bad=1
            }
            END {
                if (bad || count==0) exit 1
            }
        '

        NAMES+=("$(basename "$LIB")")
        LIBS+=("$LIB")

        ls -lh "$LIB"
    done

    echo "===== FUNCTIONAL TEST ====="

    local TEST="$ROOT/tests/test-$NAME.c"

    if [ -f "$ROOT/tests/test-$NAME.cpp" ]; then
        "$CXX" -arch arm64 -std=c++17 \
            -I"$INST/include" \
            "$ROOT/tests/test-$NAME.cpp" \
            "${LIBS[@]}" "$@" -o "$EXE"
    else
        "$CC" -arch arm64 -std=c11 \
            -I"$INST/include" \
            "$TEST" \
            "${LIBS[@]}" "$@" -o "$EXE"
    fi

    "$EXE"

    echo "===== DYNAMIC DEPENDENCIES ====="

    otool -L "$EXE"

    otool -L "$EXE" | awk '
        NR>1 &&
        index($1,"/usr/lib/")!=1 &&
        index($1,"/System/Library/")!=1 {
            print "Unexpected dependency:",$1
            bad=1
        }
        END {exit bad}
    '

    test -z "$(git -C "$SRC" status --porcelain)"

    echo "===== INSTALLING VERIFIED ARTIFACTS ====="

    ditto "$INST/include" "$PREFIX/include"
    ditto "$INST/lib" "$PREFIX/lib"

    register "${NAMES[@]}"

    bash -n "$REPO/dep-versions.env"

    echo "===== $NAME: PASS ====="
}

build_zimg() {
    prepare zimg \
        https://github.com/sekrit-twc/zimg.git \
        release-3.0.6 ZIMG

    # Bootstrap a build copy, keeping the upstream checkout unchanged.
    local COPY="$BUILD/bootstrap-source"

    if [ ! -d "$COPY" ]; then
        ditto "$SRC" "$COPY"
    fi

    if [ ! -f "$COPY/configure" ]; then
        (
            cd "$COPY"
            bash autogen.sh
        )
    fi

    mkdir -p "$BUILD/obj"

    (
        cd "$BUILD/obj"

        CFLAGS="-arch arm64 -mcpu=$ANISCR_CPU_BASELINE -isysroot $SDKROOT" \
        CXXFLAGS="-arch arm64 -mcpu=$ANISCR_CPU_BASELINE -isysroot $SDKROOT" \
        LDFLAGS="-arch arm64 -mcpu=$ANISCR_CPU_BASELINE -isysroot $SDKROOT" \
        "$COPY/configure" \
            --prefix="$PREFIX" \
            --enable-static \
            --disable-shared \
            --with-pic

        make -j"$JOBS"

        make DESTDIR="$STAGE" install
    )

    verify_install zimg -lc++ -lm -pthread
}

build_jpeg() {
    prepare jpeg-turbo \
        https://github.com/libjpeg-turbo/libjpeg-turbo.git \
        3.2.1 JPEG_TURBO

    cmake_build \
        -DENABLE_SHARED=OFF \
        -DENABLE_STATIC=ON \
        -DWITH_TURBOJPEG=ON \
        -DWITH_SIMD=ON \
        -DWITH_TOOLS=OFF \
        -DWITH_TESTS=OFF

    verify_install jpeg-turbo -lm
}

build_png() {
    prepare png \
        https://github.com/pnggroup/libpng.git \
        auto-png PNG

    cmake_build \
        -DPNG_SHARED=OFF \
        -DPNG_STATIC=ON \
        -DPNG_TESTS=OFF \
        -DPNG_TOOLS=OFF \
        -DZLIB_ROOT="$SDKROOT/usr" \
        -DZLIB_LIBRARY="$SDKROOT/usr/lib/libz.tbd" \
        -DZLIB_INCLUDE_DIR="$SDKROOT/usr/include"

    verify_install png -lz -lm
}

build_webp() {
    prepare webp \
        https://chromium.googlesource.com/webm/libwebp.git \
        v1.6.0 WEBP

    cmake_build \
        -DWEBP_BUILD_ANIM_UTILS=OFF \
        -DWEBP_BUILD_CWEBP=OFF \
        -DWEBP_BUILD_DWEBP=OFF \
        -DWEBP_BUILD_GIF2WEBP=OFF \
        -DWEBP_BUILD_IMG2WEBP=OFF \
        -DWEBP_BUILD_VWEBP=OFF \
        -DWEBP_BUILD_WEBPINFO=OFF \
        -DWEBP_BUILD_WEBPMUX=OFF \
        -DWEBP_BUILD_EXTRAS=ON \
        -DWEBP_BUILD_LIBWEBPMUX=ON \
        -DWEBP_BUILD_LIBWEBPDEMUX=ON \
        -DWEBP_USE_THREAD=ON \
        -DWEBP_ENABLE_SIMD=ON

    verify_install webp -lm -pthread
}

build_highway() {
    prepare highway \
        https://github.com/google/highway.git \
        auto-hwy HIGHWAY

    cmake_build \
        -DHWY_ENABLE_TESTS=OFF \
        -DHWY_ENABLE_EXAMPLES=OFF \
        -DHWY_ENABLE_CONTRIB=ON \
        -DHWY_ENABLE_INSTALL=ON

    verify_install highway -lm -pthread
}

PASSED=()
FAILED=()

for name in zimg jpeg png webp highway; do

    if [ "$MODE" != all ] && [ "$MODE" != "$name" ]; then
        continue
    fi

    echo
    echo "===== WO-04-A: $name ====="

    set +e

    (
        set -euo pipefail
        "build_$name"
    ) 2>&1 | tee "$ROOT/logs/04-a-$name.log"

    result="${PIPESTATUS[0]}"

    set -e

    if [ "$result" -eq 0 ]; then
        PASSED+=("$name")
    else
        FAILED+=("$name")
    fi
done

echo
echo "===== WO-04-A SUMMARY ====="

printf 'Passed: %s\n' "${PASSED[@]+"${PASSED[@]}"}"
printf 'Failed: %s\n' "${FAILED[@]+"${FAILED[@]}"}"

source "$REPO/dep-versions.env"

echo "Total archives: $VERIFIED_ARCHIVE_COUNT"
echo "Substantive archives: $SUBSTANTIVE_ARCHIVE_COUNT"

if [ "${#FAILED[@]}" -ne 0 ]; then
    echo "===== RESULT: PARTIAL ====="
    exit 1
fi

if [ "${ANISCR_DEFER_GLOBAL_AUDIT:-0}" != 1 ]; then
    bash "$REPO/scripts/audit-static-libraries.sh"
fi

echo "===== WO-04-A: PASS ====="
