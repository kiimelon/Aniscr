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

export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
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
        -DCMAKE_PREFIX_PATH="$PREFIX" \
        -DCMAKE_IGNORE_PREFIX_PATH="/opt/homebrew;/usr/local" \
        -DCMAKE_FIND_PACKAGE_PREFER_CONFIG=ON \
        -DCMAKE_FIND_ROOT_PATH="$PREFIX;$SDKROOT" \
        -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY \
        -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY \
        -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=ONLY \
        "$@"

    cmake --build "$BUILD" --parallel "$JOBS"

    DESTDIR="$STAGE" cmake --install "$BUILD"
}

register() {
    python3 - "$REPO/dep-versions.env" "$BATCH" "$@" <<'PY'
from pathlib import Path
import re,sys

p=Path(sys.argv[1])
s=p.read_text()
batch_id=sys.argv[2]
names=sys.argv[3:]

pattern=rf'^BATCH_{batch_id}_ARCHIVES="([^"]*)"'
m=re.search(pattern,s,re.M)

entries=m.group(1).split() if m else []

for name in names:
    if name not in entries:
        entries.append(name)

block=f'BATCH_{batch_id}_ARCHIVES="\n' + "\n".join(entries) + '\n"'

if m:
    s=re.sub(pattern,lambda _:block,s,count=1,flags=re.M)
else:
    marker="# END STATIC ARCHIVE REGISTRY"
    assert marker in s
    s=s.replace(marker,block+f"\nBATCH_{batch_id}_ARCHIVE_COUNT=0\n"+marker)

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

print(f"Batch {batch_id} archives: {len(entries)}")
print(f"Total verified archives: {len(all_names)}")
print("Registry update: PASS")
PY
}

verify_install() {
    python3 "$REPO/scripts/audit-deployment.py" "$ANISCR_DEPLOYMENT_TARGET" "$STAGE$PREFIX/lib"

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

BATCH=04

stable_tag() {
    local url="$1"
    local pattern="$2"
    local key="$3"

    local saved

    saved="$(python3 - "$REPO/dep-versions.env" "$key" <<'PY'
import sys,re
s=open(sys.argv[1]).read()
m=re.search(
    rf'^{sys.argv[2]}_TAG="([^"$]+)"$',
    s,re.M
)
print(m.group(1) if m else "")
PY
)"

    if [ -n "$saved" ]; then
        printf '%s\n' "$saved"
    else
        latest_tag "$url" "$pattern"
    fi
}

build_brotli() {
    BATCH=07

    local url="https://github.com/google/brotli.git"
    local tag

    tag="$(stable_tag "$url" 'v1\.\d+\.\d+' BROTLI)"

    prepare brotli "$url" "$tag" BROTLI

    cmake_build \
        -DBROTLI_BUILD_FOR_PACKAGE=OFF \
        -DBROTLI_BUILD_TOOLS=OFF \
        -DBROTLI_DISABLE_TESTS=ON

    verify_install brotli -lm

    # Preserve the actual batch assignment in documentation.
    python3 - "$REPO/dep-versions.env" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])
s=p.read_text()
s=s.replace(
    "# BROTLI (Batch 04)",
    "# BROTLI (Batch 07)"
)
p.write_text(s)
PY
}

build_openjpeg() {
    BATCH=04

    local url="https://github.com/uclouvain/openjpeg.git"
    local tag

    tag="$(stable_tag "$url" 'v2\.\d+\.\d+' OPENJPEG)"

    prepare openjpeg "$url" "$tag" OPENJPEG

    cmake_build \
        -DBUILD_CODEC=OFF \
        -DBUILD_TESTING=OFF \
        -DBUILD_DOC=OFF \
        -DBUILD_JPIP=OFF

    local inc

    inc="$(find "$STAGE$PREFIX/include" \
        -name openjpeg.h -print | head -1)"

    test -f "$inc"

    verify_install openjpeg \
        -I"$(dirname "$inc")" \
        -lm -pthread
}

build_tiff() {
    BATCH=04

    local url="https://gitlab.com/libtiff/libtiff.git"
    local tag

    tag="$(stable_tag "$url" 'v4\.\d+\.\d+' TIFF)"

    prepare tiff "$url" "$tag" TIFF

    cmake_build \
        -Dtiff-tools=OFF \
        -Dtiff-tests=OFF \
        -Dtiff-contrib=OFF \
        -Dtiff-docs=OFF \
        -Dcxx=ON \
        -Djpeg=ON \
        -Dwebp=ON \
        -Dzlib=ON \
        -Dzstd=OFF \
        -Dlzma=OFF \
        -Djbig=OFF \
        -Dlerc=OFF \
        -Dlibdeflate=OFF \
        -DJPEG_LIBRARY="$PREFIX/lib/libjpeg.a" \
        -DJPEG_INCLUDE_DIR="$PREFIX/include" \
        -DZLIB_LIBRARY="$SDKROOT/usr/lib/libz.tbd" \
        -DZLIB_INCLUDE_DIR="$SDKROOT/usr/include"

    verify_install tiff \
        "$PREFIX/lib/libjpeg.a" \
        "$PREFIX/lib/libwebp.a" \
        "$PREFIX/lib/libsharpyuv.a" \
        -lz -lc++ -lm -pthread
}

build_heif() {
    BATCH=04

    local url="https://github.com/strukturag/libheif.git"
    local tag

    tag="$(stable_tag "$url" 'v1\.\d+\.\d+' HEIF)"

    prepare heif "$url" "$tag" HEIF

    local vvenc_config vvdec_config

    vvenc_config="$(find "$PREFIX/lib" -type f \
        -iname '*vvenc*config.cmake' \
        | head -1)"

    vvdec_config="$(find "$PREFIX/lib" -type f \
        -iname '*vvdec*config.cmake' \
        | head -1)"

    local vvc_args=()

    if [ -n "$vvenc_config" ]; then
        vvc_args+=("-Dvvenc_DIR=$(dirname "$vvenc_config")")
    fi

    if [ -n "$vvdec_config" ]; then
        vvc_args+=("-Dvvdec_DIR=$(dirname "$vvdec_config")")
    fi

    cmake_build \
        ${vvc_args[@]+"${vvc_args[@]}"} \
        -DBUILD_TESTING=OFF \
        -DWITH_EXAMPLES=OFF \
        -DENABLE_PLUGIN_LOADING=OFF \
        -DWITH_LIBDE265=OFF \
        -DWITH_FFMPEG_DECODER=OFF \
        -DWITH_X265=ON \
        -DWITH_X265_PLUGIN=OFF \
        -DWITH_AOM_ENCODER=ON \
        -DWITH_AOM_ENCODER_PLUGIN=OFF \
        -DWITH_AOM_DECODER=ON \
        -DWITH_AOM_DECODER_PLUGIN=OFF \
        -DWITH_DAV1D=ON \
        -DWITH_DAV1D_PLUGIN=OFF \
        -DWITH_SvtEnc=ON \
        -DWITH_SvtEnc_PLUGIN=OFF \
        -DWITH_JPEG_ENCODER=ON \
        -DWITH_JPEG_ENCODER_PLUGIN=OFF \
        -DWITH_JPEG_DECODER=ON \
        -DWITH_JPEG_DECODER_PLUGIN=OFF \
        -DWITH_OpenJPEG_ENCODER=ON \
        -DWITH_OpenJPEG_ENCODER_PLUGIN=OFF \
        -DWITH_OpenJPEG_DECODER=ON \
        -DWITH_OpenJPEG_DECODER_PLUGIN=OFF \
        -DWITH_VVENC=ON \
        -DWITH_VVENC_PLUGIN=OFF \
        -DWITH_VVDEC=ON \
        -DWITH_VVDEC_PLUGIN=OFF \
        -DWITH_X264=ON \
        -DWITH_X264_PLUGIN=OFF \
        -DWITH_OpenH264_ENCODER=ON \
        -DWITH_OpenH264_ENCODER_PLUGIN=OFF \
        -DWITH_OpenH264_DECODER=ON \
        -DWITH_OpenH264_DECODER_PLUGIN=OFF \
        -DWITH_KVAZAAR=OFF \
        -DWITH_OPENJPH_ENCODER=OFF \
        -DWITH_UVG266=OFF \
        -DWITH_WEBCODECS=OFF

    verify_install heif \
        "$PREFIX/lib/libx265.a" \
        "$PREFIX/lib/libaom.a" \
        "$PREFIX/lib/libdav1d.a" \
        "$PREFIX/lib/libSvtAv1Enc.a" \
        "$PREFIX/lib/libjpeg.a" \
        "$PREFIX/lib/libopenjp2.a" \
        "$PREFIX/lib/libvvenc.a" \
        "$PREFIX/lib/libvvdec.a" \
        "$PREFIX/lib/libx264.a" \
        "$PREFIX/lib/libopenh264.a" \
        "$PREFIX/lib/libsharpyuv.a" \
        -lc++ -lz -lm -pthread
}

build_yuv() {
    BATCH=04

    local url="https://chromium.googlesource.com/libyuv/libyuv"
    local commit
    local saved

    saved="$(python3 - "$REPO/dep-versions.env" <<'PY'
import re,sys
s=open(sys.argv[1]).read()
m=re.search(r'^LIBYUV_COMMIT="([^"]+)"$',s,re.M)
print(m.group(1) if m else "")
PY
)"

    if [ -n "$saved" ]; then
        commit="$saved"
    else
        commit="$(git ls-remote "$url" \
            refs/heads/stable | awk 'NR==1 {print $1}')"
    fi

    test "${#commit}" -eq 40

    VERSION="${commit:0:12}"

    SRC="$ROOT/source/libyuv-$VERSION"
    BUILD="$ROOT/build/libyuv-$VERSION"
    STAGE="$ROOT/build/libyuv-install"

    python3 - "$REPO/dep-versions.env" \
        "$commit" "$VERSION" "$url" <<'PY'
from pathlib import Path
import sys

p=Path(sys.argv[1])
s=p.read_text()

if "LIBYUV_COMMIT=" not in s:
    block=f'''
# libyuv (Batch 04)
LIBYUV_VERSION="{sys.argv[3]}"
LIBYUV_BRANCH="stable"
LIBYUV_REPO="{sys.argv[4]}"
LIBYUV_COMMIT="{sys.argv[2]}"

'''
    marker="# BEGIN STATIC ARCHIVE REGISTRY"
    assert marker in s
    p.write_text(s.replace(marker,block+marker,1))
PY

    if [ ! -d "$SRC/.git" ]; then
        git init "$SRC"
        git -C "$SRC" remote add origin "$url"
        git -C "$SRC" fetch --depth 1 origin "$commit"
        git -C "$SRC" checkout --detach FETCH_HEAD
    fi

    test "$(git -C "$SRC" rev-parse HEAD)" = "$commit"
    test -z "$(git -C "$SRC" status --porcelain)"

    mkdir -p "$BUILD"
    mkdir -p "$STAGE$PREFIX/lib"
    mkdir -p "$STAGE$PREFIX/include"

    cmake \
        -S "$SRC" \
        -B "$BUILD" \
        -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_OSX_ARCHITECTURES=arm64 \
        -DCMAKE_OSX_SYSROOT="$SDKROOT" \
        -DCMAKE_OSX_DEPLOYMENT_TARGET=$ANISCR_DEPLOYMENT_TARGET \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
        -DBUILD_SHARED_LIBS=OFF \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
        -DTEST=OFF \
        -DCMAKE_PREFIX_PATH="$PREFIX" \
        -DCMAKE_IGNORE_PREFIX_PATH="/opt/homebrew;/usr/local" \
        -DJPEG_LIBRARY="$PREFIX/lib/libjpeg.a" \
        -DJPEG_INCLUDE_DIR="$PREFIX/include"

    echo "===== LIBYUV STATIC TARGET ====="

    cmake --build "$BUILD" --target yuv \
        --parallel "$JOBS" ||
    cmake --build "$BUILD" --target yuv_static \
        --parallel "$JOBS"

    local archive

    archive="$(find "$BUILD" -type f \
        -name libyuv.a -print | head -1)"

    test -f "$archive"

    cp "$archive" "$STAGE$PREFIX/lib/libyuv.a"

    ditto "$SRC/include" "$STAGE$PREFIX/include"

    mkdir -p "$STAGE$PREFIX/lib/pkgconfig"

    cat > "$STAGE$PREFIX/lib/pkgconfig/libyuv.pc" <<PC
prefix=$PREFIX
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: libyuv
Description: YUV conversion and scaling
Version: $VERSION
Libs: -L\${libdir} -lyuv
Libs.private: -ljpeg -lc++ -lm
Cflags: -I\${includedir}
PC

    verify_install yuv \
        "$PREFIX/lib/libjpeg.a" \
        -lc++ -lm
}

build_jxl() {
    BATCH=04

    test -f "$PREFIX/lib/libhwy.a"
    test -f "$PREFIX/lib/libbrotlienc.a"
    test -f "$PREFIX/lib/libbrotlidec.a"
    test -f "$PREFIX/lib/libbrotlicommon.a"
    test -f "$PREFIX/lib/liblcms2.a"

    prepare jxl \
        https://github.com/libjxl/libjxl.git \
        v0.13.0 JXL

    local hwy_config

    hwy_config="$(find "$PREFIX/lib" -type f -iname '*hwy*config.cmake' | head -1)"

    if [ -z "$hwy_config" ]; then
        echo "Installed Highway CMake config missing"
        return 1
    fi

    echo "Highway CMake config: $hwy_config"

    cmake_build \
        -DCMAKE_PROJECT_INCLUDE="$ROOT/scripts/cmake/jxl-highway.cmake" \
        -DCMAKE_FIND_PACKAGE_TARGETS_GLOBAL=ON \
        -DHWY_DIR="$(dirname "$hwy_config")" \
        -DPKG_CONFIG_USE_CMAKE_PREFIX_PATH=ON \
        -DBUILD_TESTING=OFF \
        -DJPEGXL_ENABLE_TOOLS=OFF \
        -DJPEGXL_ENABLE_DEVTOOLS=OFF \
        -DJPEGXL_ENABLE_BENCHMARK=OFF \
        -DJPEGXL_ENABLE_EXAMPLES=OFF \
        -DJPEGXL_ENABLE_DOXYGEN=OFF \
        -DJPEGXL_ENABLE_MANPAGES=OFF \
        -DJPEGXL_ENABLE_JNI=OFF \
        -DJPEGXL_ENABLE_SJPEG=OFF \
        -DJPEGXL_ENABLE_OPENEXR=OFF \
        -DJPEGXL_ENABLE_TCMALLOC=OFF \
        -DJPEGXL_ENABLE_PLUGINS=OFF \
        -DJPEGXL_ENABLE_SKCMS=OFF \
        -DJPEGXL_FORCE_SYSTEM_HWY=ON \
        -DJPEGXL_FORCE_SYSTEM_BROTLI=ON \
        -DJPEGXL_FORCE_SYSTEM_LCMS2=ON

    verify_install jxl \
        "$PREFIX/lib/libhwy.a" \
        "$PREFIX/lib/libbrotlienc.a" \
        "$PREFIX/lib/libbrotlidec.a" \
        "$PREFIX/lib/libbrotlicommon.a" \
        "$PREFIX/lib/liblcms2.a" \
        "$PREFIX/lib/libjpeg.a" \
        -lc++ -lm -pthread
}

case "$MODE" in
    all|brotli|openjpeg|tiff|heif|yuv|jxl)
        ;;
    *)
        echo "Invalid project: $MODE"
        exit 2
        ;;
esac

PASS_COUNT=0
FAIL_COUNT=0

PASSED=""
FAILED=""

for name in brotli openjpeg tiff heif yuv jxl
do
    if [ "$MODE" != all ] && [ "$MODE" != "$name" ]; then
        continue
    fi

    echo
    echo "===== WO-04-B: $name ====="

    set +e

    (
        set -euo pipefail
        "build_$name"
    ) 2>&1 | tee "$ROOT/logs/04-b-$name.log"

    result="${PIPESTATUS[0]}"

    set -e

    if [ "$result" -eq 0 ]; then
        PASS_COUNT=$((PASS_COUNT+1))
        PASSED="$PASSED $name"
    else
        FAIL_COUNT=$((FAIL_COUNT+1))
        FAILED="$FAILED $name"
    fi
done

echo
echo "===== WO-04-B SUMMARY ====="
echo "Passed ($PASS_COUNT):$PASSED"
echo "Failed ($FAIL_COUNT):$FAILED"

source "$REPO/dep-versions.env"

echo "Total archives: $VERIFIED_ARCHIVE_COUNT"
echo "Substantive archives: $SUBSTANTIVE_ARCHIVE_COUNT"

if [ "$FAIL_COUNT" -ne 0 ]; then
    echo "===== RESULT: PARTIAL ====="
    exit 1
fi

if [ "${ANISCR_DEFER_GLOBAL_AUDIT:-0}" != 1 ]; then
    bash "$REPO/scripts/audit-static-libraries.sh"
fi

echo "===== WO-04-B: PASS ====="
