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
        f"\n# {key} (Batch 07)\n"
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

BATCH=07

prepare_archive() {
    local NAME="$1"
    local KEY="$2"
    local VER="$3"
    local URL="$4"
    local EXPECTED="${5:-}"

    VERSION="$VER"

    SRC="$ROOT/source/$NAME-$VERSION"
    BUILD="$ROOT/build/$NAME-$VERSION"
    STAGE="$ROOT/build/$NAME-install"

    local DOWNLOAD="$ROOT/source/$(basename "$URL")"
    local HASH
    local PIN

    mkdir -p "$BUILD" "$STAGE"

    # Register the intended version and official source first.
    python3 - "$REPO/dep-versions.env" \
        "$KEY" "$VERSION" "$URL" <<'PY'
from pathlib import Path
import sys,re

p=Path(sys.argv[1])
key,version,url=sys.argv[2:]

s=p.read_text()

values={
    "VERSION":version,
    "URL":url,
    "SHA256":"",
}

missing=[]

for k,v in values.items():
    name=f"{key}_{k}"
    m=re.search(rf'^{name}="([^"]*)"$',s,re.M)

    if not m:
        missing.append(f'{name}="{v}"')
    elif k!="SHA256":
        assert m.group(1)==v, name

if missing:
    marker="# BEGIN STATIC ARCHIVE REGISTRY"
    assert marker in s
    s=s.replace(
        marker,
        f"\n# {key} (Batch 07)\n"
        +"\n".join(missing)+"\n\n"+marker,
        1
    )

p.write_text(s)
PY

    PIN="$(python3 - "$REPO/dep-versions.env" "$KEY" <<'PY'
import sys,re
s=open(sys.argv[1]).read()
m=re.search(
    rf'^{sys.argv[2]}_SHA256="([^"]*)"$',
    s,re.M
)
print(m.group(1) if m else "")
PY
)"

    if [ ! -f "$DOWNLOAD" ]; then
        curl --fail --location \
            --retry 3 \
            --connect-timeout 30 \
            "$URL" \
            -o "$DOWNLOAD.part"

        mv "$DOWNLOAD.part" "$DOWNLOAD"
    fi

    HASH="$(shasum -a 256 "$DOWNLOAD" | awk '{print $1}')"

    if [ -n "$EXPECTED" ]; then
        test "$HASH" = "$EXPECTED"
        echo "Official SHA256: PASS"
    fi

    if [ -n "$PIN" ]; then
        test "$HASH" = "$PIN"
        echo "Locked SHA256: PASS"
    fi

    python3 - "$REPO/dep-versions.env" \
        "$KEY" "$HASH" <<'PY'
from pathlib import Path
import sys,re

p=Path(sys.argv[1])
key,digest=sys.argv[2:]
s=p.read_text()

pattern=rf'^{key}_SHA256="([^"]*)"$'

m=re.search(pattern,s,re.M)
assert m

if m.group(1):
    assert m.group(1)==digest

s=re.sub(
    pattern,
    lambda _:f'{key}_SHA256="{digest}"',
    s,count=1,flags=re.M
)

p.write_text(s)
PY

    if [ ! -d "$SRC" ]; then
        mkdir -p "$SRC"
        tar -xf "$DOWNLOAD" \
            --strip-components=1 \
            -C "$SRC"
    fi

    echo "Version: $VERSION"
    echo "SHA256: $HASH"
    echo "Source archive locked: PASS"
}

autotools_build() {
    mkdir -p "$BUILD/obj"

    (
        cd "$BUILD/obj"

        export CFLAGS="-arch arm64 -mcpu=$ANISCR_CPU_BASELINE -isysroot $SDKROOT -mmacosx-version-min=$ANISCR_DEPLOYMENT_TARGET"
        export CXXFLAGS="$CFLAGS"
        export CPPFLAGS="-I$PREFIX/include"
        export LDFLAGS="-arch arm64 -L$PREFIX/lib -isysroot $SDKROOT -mmacosx-version-min=$ANISCR_DEPLOYMENT_TARGET"

        "$SRC/configure" \
            --prefix="$PREFIX" \
            --libdir="$PREFIX/lib" \
            --enable-static \
            --disable-shared \
            --with-pic \
            "$@"

        # VORBIS_LEGACY_LINKER_COMPAT
        if [ "$(basename "$SRC")" = "vorbis-1.3.7" ]; then

            python3 - <<'PYFIX'
from pathlib import Path

root = Path.cwd()
changed = 0

for p in root.rglob("*"):

    if not p.is_file():
        continue

    if p.name not in ("Makefile", "libtool", "config.status"):
        continue

    s = p.read_text(errors="surrogateescape")

    if "-force_cpusubtype_ALL" not in s:
        continue

    s = s.replace(
        "-Wl,-force_cpusubtype_ALL", ""
    )

    s = s.replace(
        "-Xlinker -force_cpusubtype_ALL", ""
    )

    s = s.replace(
        "-force_cpusubtype_ALL", ""
    )

    p.write_text(s, errors="surrogateescape")

    print("Corrected:", p)
    changed += 1

print("Generated build files corrected:", changed)
PYFIX

        fi

        make -j"$JOBS"

        make DESTDIR="$STAGE" install
    )
}

# Archive-based projects have no upstream Git checkout.
# Keep verification separate from source acquisition.
verify_release() {
    python3 "$REPO/scripts/audit-deployment.py" "$ANISCR_DEPLOYMENT_TARGET" "$STAGE$PREFIX/lib"

    local name="$1"
    shift

    local INST="$STAGE$PREFIX"
    local EXE="$BUILD/test-$name"
    local lib

    local LIBS=()
    local NAMES=()

    echo "===== ARCHIVE VERIFICATION ====="

    test -d "$INST/lib"
    test -d "$INST/include"

    if find "$INST" -name '*.dylib' | grep .; then
        echo "Unexpected dynamic library"
        return 1
    fi

    for lib in "$INST"/lib/*.a
    do
        test -f "$lib"

        if [ -L "$lib" ]; then
            continue
        fi

        test "$(lipo -archs "$lib")" = arm64

        xcrun ar -t "$lib" > "$BUILD/archive-members.txt"
        test -s "$BUILD/archive-members.txt"

        xcrun otool -l "$lib" | awk '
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

        LIBS+=("$lib")
        NAMES+=("$(basename "$lib")")

        ls -lh "$lib"
    done

    echo "===== FUNCTIONAL TEST ====="

    "$CC" \
        -arch arm64 \
        -std=c11 \
        -I"$INST/include" \
        -I"$PREFIX/include" \
        "$ROOT/tests/test-$name.c" \
        "${LIBS[@]}" \
        "$@" \
        -o "$EXE"

    "$EXE"

    if [ -f "$ROOT/tests/test-$name.cpp" ]; then

        "$CXX" \
            -arch arm64 \
            -std=c++17 \
            -I"$INST/include" \
            -I"$PREFIX/include" \
            "$ROOT/tests/test-$name.cpp" \
            "${LIBS[@]}" \
            "$@" \
            -o "$EXE-cxx"

        "$EXE-cxx"

        otool -L "$EXE-cxx" | awk '
            NR>1 &&
            index($1,"/usr/lib/")!=1 &&
            index($1,"/System/Library/")!=1 {
                print "Unexpected dependency:",$1
                bad=1
            }
            END {exit bad}
        '
    fi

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

    echo "===== INSTALL VERIFIED LIBRARIES ====="

    ditto "$INST/include" "$PREFIX/include"
    ditto "$INST/lib" "$PREFIX/lib"

    register "${NAMES[@]}"

    bash -n "$REPO/dep-versions.env"

    echo "===== $name: PASS ====="
}

stable_tag() {

    local repo="$1"
    local key="$2"
    local tag

    tag="$(
        sed -n "s/^${key}_TAG=\"\([^\"]*\)\"$/\1/p" \
            "$REPO/dep-versions.env"
    )"

    if [ -z "$tag" ]; then

        tag="$(
            git ls-remote \
                --tags \
                --refs \
                --sort=-version:refname \
                "$repo" |
            awk '
                $2 ~ /^refs\/tags\/v[0-9]+\.[0-9]+\.[0-9]+$/ {
                    if (!found) {
                        sub(/^refs\/tags\//,"",$2)
                        print $2
                        found=1
                    }
                }
            '
        )"

    fi

    test -n "$tag"

    printf '%s\n' "$tag"
}

build_cmake_subdir() {

    local subdir="$1"

    shift

    mkdir -p "$BUILD" "$STAGE"

    cmake \
        -S "$SRC/$subdir" \
        -B "$BUILD" \
        -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_OSX_ARCHITECTURES=arm64 \
        -DCMAKE_OSX_SYSROOT="$SDKROOT" \
        -DCMAKE_OSX_DEPLOYMENT_TARGET=$ANISCR_DEPLOYMENT_TARGET \
        -DCMAKE_C_COMPILER="$CC" \
        -DCMAKE_CXX_COMPILER="$CXX" \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
        -DCMAKE_IGNORE_PREFIX_PATH="/opt/homebrew;/usr/local" \
        -DBUILD_SHARED_LIBS=OFF \
        "$@"

    cmake --build "$BUILD" \
        --parallel "$JOBS"

    DESTDIR="$STAGE" \
        cmake --install "$BUILD"
}

select_release_tag() {

    local repo="$1"
    local key="$2"
    local tag

    tag="$(
        sed -n "s/^${key}_TAG=\"\([^\"]*\)\"$/\1/p" \
            "$REPO/dep-versions.env"
    )"

    if [ -z "$tag" ]; then

        tag="$(
            git ls-remote \
                --tags \
                --refs \
                --sort=-version:refname \
                "$repo" |
            awk '
                $2 ~ /^refs\/tags\/v?[0-9]+\.[0-9]+\.[0-9]+$/ {
                    if (!found) {
                        sub(/^refs\/tags\//,"",$2)
                        print $2
                        found=1
                    }
                }
            '
        )"

    fi

    test -n "$tag"

    printf '%s\n' "$tag"
}

build_snappy() {

    local repo="https://github.com/google/snappy.git"
    local tag

    tag="$(select_release_tag "$repo" SNAPPY)"

    prepare snappy "$repo" "$tag" SNAPPY

    cmake_build \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
        -DBUILD_SHARED_LIBS=OFF \
        -DSNAPPY_BUILD_TESTS=OFF \
        -DSNAPPY_BUILD_BENCHMARKS=OFF \
        -DSNAPPY_INSTALL=ON

    local inst="$STAGE$PREFIX"

    test -f "$inst/lib/libsnappy.a"

    if [ ! -f "$inst/lib/pkgconfig/snappy.pc" ]; then

        mkdir -p "$inst/lib/pkgconfig"

        cat > "$inst/lib/pkgconfig/snappy.pc" <<PC
prefix=$PREFIX
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: snappy
Description: Snappy lossless compression
Version: ${tag#v}
Libs: -L\${libdir} -lsnappy
Libs.private: -lc++
Cflags: -I\${includedir}
PC

    fi

    verify_install snappy -lc++ -lm
}

build_libarchive() {

    local repo="https://github.com/libarchive/libarchive.git"
    local tag

    tag="$(select_release_tag "$repo" LIBARCHIVE)"

    prepare libarchive "$repo" "$tag" LIBARCHIVE

    for lib in \
        liblz4.a libzstd.a libz.a libbz2.a \
        libcrypto.a libssl.a libxml2.a
    do
        test -f "$PREFIX/lib/$lib"
    done

    cmake_build \
        -DCMAKE_PREFIX_PATH="$PREFIX" \
        -DCMAKE_IGNORE_PREFIX_PATH="/opt/homebrew;/usr/local" \
        -DBUILD_SHARED_LIBS=OFF \
        -DENABLE_TEST=OFF \
        -DENABLE_TAR=OFF \
        -DENABLE_CPIO=OFF \
        -DENABLE_CAT=OFF \
        -DENABLE_UNZIP=OFF \
        -DENABLE_LZ4=ON \
        -DENABLE_ZSTD=ON \
        -DENABLE_ZLIB=ON \
        -DENABLE_BZip2=ON \
        -DENABLE_LIBXML2=ON \
        -DENABLE_OPENSSL=ON \
        -DENABLE_LZMA=OFF \
        -DENABLE_LZO=OFF \
        -DENABLE_LIBB2=OFF \
        -DENABLE_NETTLE=OFF \
        -DENABLE_MBEDTLS=OFF \
        -DENABLE_EXPAT=OFF \
        -DENABLE_PCREPOSIX=OFF \
        -DENABLE_PCRE2POSIX=OFF \
        -DENABLE_LIBGCC=OFF \
        -DENABLE_ACL=OFF \
        -DZLIB_USE_STATIC_LIBS=ON \
        -DZLIB_LIBRARY="$PREFIX/lib/libz.a" \
        -DZLIB_INCLUDE_DIR="$PREFIX/include" \
        -DBZIP2_LIBRARIES="$PREFIX/lib/libbz2.a" \
        -DBZIP2_LIBRARY_RELEASE="$PREFIX/lib/libbz2.a" \
        -DBZIP2_INCLUDE_DIR="$PREFIX/include" \
        -DLZ4_LIBRARY="$PREFIX/lib/liblz4.a" \
        -DLZ4_INCLUDE_DIR="$PREFIX/include" \
        -DZSTD_LIBRARY="$PREFIX/lib/libzstd.a" \
        -DZSTD_INCLUDE_DIR="$PREFIX/include" \
        -DLIBXML2_LIBRARY="$PREFIX/lib/libxml2.a" \
        -DLIBXML2_INCLUDE_DIR="$PREFIX/include/libxml2" \
        -DOPENSSL_ROOT_DIR="$PREFIX" \
        -DOPENSSL_USE_STATIC_LIBS=TRUE \
        -DOPENSSL_CRYPTO_LIBRARY="$PREFIX/lib/libcrypto.a" \
        -DOPENSSL_SSL_LIBRARY="$PREFIX/lib/libssl.a" \
        -DOPENSSL_INCLUDE_DIR="$PREFIX/include"

    printf '\n===== LIBARCHIVE DEPENDENCY CONFIGURATION =====\n'

    grep -E '^(ENABLE_|.*_LIBRARY:|.*_LIBRARY_RELEASE:)' \
        "$BUILD/CMakeCache.txt" || true

    verify_install libarchive \
        "$PREFIX/lib/libxml2.a" \
        "$PREFIX/lib/libssl.a" \
        "$PREFIX/lib/libcrypto.a" \
        "$PREFIX/lib/liblz4.a" \
        "$PREFIX/lib/libzstd.a" \
        "$PREFIX/lib/libbz2.a" \
        "$PREFIX/lib/libz.a" \
        -liconv -lm -pthread

    bash "$ROOT/scripts/fix-07-pkgconfig.sh"
}

build_videolan_meson() {

    local native="$BUILD/aniscr-native.ini"

    mkdir -p "$BUILD" "$STAGE"

    cat > "$native" <<NATIVE
[binaries]
c = '$CC'
cpp = '$CXX'

[built-in options]
c_args = ['-arch', 'arm64', '-mcpu=$ANISCR_CPU_BASELINE', '-isysroot', '$SDKROOT', '-mmacosx-version-min=$ANISCR_DEPLOYMENT_TARGET']
cpp_args = ['-arch', 'arm64', '-mcpu=$ANISCR_CPU_BASELINE', '-isysroot', '$SDKROOT', '-mmacosx-version-min=$ANISCR_DEPLOYMENT_TARGET']
c_link_args = ['-arch', 'arm64', '-mcpu=$ANISCR_CPU_BASELINE', '-isysroot', '$SDKROOT', '-mmacosx-version-min=$ANISCR_DEPLOYMENT_TARGET']
cpp_link_args = ['-arch', 'arm64', '-mcpu=$ANISCR_CPU_BASELINE', '-isysroot', '$SDKROOT', '-mmacosx-version-min=$ANISCR_DEPLOYMENT_TARGET']
NATIVE

    local options=()
    local option
    local value

    while IFS=: read -r option value
    do
        options+=("-D$option=$value")
    done < <(
        python3 - "$SRC" <<'PY'
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])

for filename in ("meson.options", "meson_options.txt"):

    p = root / filename

    if not p.is_file():
        continue

    s = p.read_text()

    for name, body in re.findall(
        r"option\s*\(\s*['\"]([^'\"]+)['\"]\s*,(.*?)\)",
        s, re.S
    ):

        m = re.search(
            r"type\s*:\s*['\"]([^'\"]+)['\"]",
            body
        )

        if not m:
            continue

        kind = m.group(1)

        if name in {
            "tests", "test", "examples",
            "tools", "docs", "doc",
            "bdjava", "bdj", "java",
            "bdjava-jar", "bdj-jar"
        }:

            if kind == "boolean":
                print(f"{name}:false")

            elif kind == "feature":
                print(f"{name}:disabled")

        if name in {
            "libudfread", "udfread",
            "fontconfig", "freetype",
            "libxml2"
        }:

            if kind == "boolean":
                print(f"{name}:true")

            elif kind == "feature":
                print(f"{name}:enabled")
PY
    )

    local config=(
        "--prefix=$PREFIX"
        "--libdir=lib"
        "--buildtype=release"
        "--default-library=static"
        "--wrap-mode=nofallback"
        "-Dprefer_static=true"
    )

    export PKG_CONFIG_PATH=""
    export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

    if [ -f "$BUILD/obj/meson-private/coredata.dat" ]; then

        meson setup \
            --wipe \
            "$BUILD/obj" "$SRC" \
            --native-file "$native" \
            "${config[@]}" ${options[@]+"${options[@]}"}

    else

        meson setup \
            "$BUILD/obj" "$SRC" \
            --native-file "$native" \
            "${config[@]}" ${options[@]+"${options[@]}"}

    fi

    meson compile \
        -C "$BUILD/obj" \
        -j "$JOBS"

    DESTDIR="$STAGE" \
        meson install -C "$BUILD/obj"
}

build_udfread() {

    local repo="https://code.videolan.org/videolan/libudfread.git"
    local tag

    tag="$(select_release_tag "$repo" LIBUDFREAD)"

    prepare udfread "$repo" "$tag" LIBUDFREAD

    if [ -f "$SRC/meson.build" ]; then

        build_videolan_meson

    else

        local work="$BUILD/work"

        mkdir -p "$work"

        rsync -a --delete "$SRC/" "$work/"

        SRC="$work"

        if [ ! -x "$SRC/configure" ]; then

            (
                cd "$SRC"
                autoreconf -fiv
            )

        fi

        autotools_build

    fi

    verify_install udfread -lm -pthread
}

build_bluray() {

    local repo="https://code.videolan.org/videolan/libbluray.git"
    local tag

    tag="$(select_release_tag "$repo" LIBBLURAY)"

    prepare bluray "$repo" "$tag" LIBBLURAY

    test -f "$PREFIX/lib/libudfread.a"

    export PKG_CONFIG_PATH=""
    export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

    printf '\n===== BLURAY REQUIRED DEPENDENCIES =====\n'

    pkg-config --static --cflags --libs \
        libudfread \
        fontconfig \
        freetype2 \
        libxml-2.0

    if [ -f "$SRC/meson.build" ]; then

        build_videolan_meson

    else

        local work="$BUILD/work"

        mkdir -p "$work"

        rsync -a --delete "$SRC/" "$work/"

        SRC="$work"

        if [ ! -x "$SRC/configure" ]; then

            (
                cd "$SRC"
                autoreconf -fiv
            )

        fi

        local options=()

        local help

        help="$("$SRC/configure" --help)"

        if grep -q -- '--disable-bdjava-jar' <<< "$help"; then
            options+=("--disable-bdjava-jar")
        elif grep -q -- '--enable-bdjava-jar' <<< "$help"; then
            options+=("--disable-bdjava-jar")
        fi

        if grep -q -- '--enable-examples' <<< "$help"; then
            options+=("--disable-examples")
        fi

        if grep -q -- '--with-libudfread' <<< "$help"; then
            options+=("--with-libudfread")
        fi

        autotools_build ${options[@]+"${options[@]}"}

    fi

    verify_install bluray \
        "$PREFIX/lib/libudfread.a" \
        "$PREFIX/lib/libfontconfig.a" \
        "$PREFIX/lib/libfreetype.a" \
        "$PREFIX/lib/libxml2.a" \
        "$PREFIX/lib/libbz2.a" \
        "$PREFIX/lib/libz.a" \
        -lexpat -Wl,-weak-lhvf -liconv \
        -framework CoreFoundation -framework DiskArbitration \
        -framework CoreServices \
        -framework IOKit \
        -lm -ldl -pthread

}

case "$MODE" in
    all|snappy|libarchive|udfread|bluray)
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

for name in snappy libarchive udfread bluray
do

    if [ "$MODE" != all ] && [ "$MODE" != "$name" ]; then
        continue
    fi

    printf '\n===== WO-07-B: %s =====\n' "$name"

    set +e

    (
        set -euo pipefail
        "build_$name"
    ) 2>&1 | tee "$ROOT/logs/07-b-$name.log"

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

printf '\n===== WO-07-B SUMMARY =====\n'

echo "Passed ($PASS_COUNT):$PASSED"
echo "Failed ($FAIL_COUNT):$FAILED"

source "$REPO/dep-versions.env"

echo "Batch 07 archives: $BATCH_07_ARCHIVE_COUNT"
echo "Total archives: $VERIFIED_ARCHIVE_COUNT"
echo "Substantive archives: $SUBSTANTIVE_ARCHIVE_COUNT"

if [ "${ANISCR_DEFER_GLOBAL_AUDIT:-0}" != 1 ]; then

    bash "$REPO/scripts/audit-static-libraries.sh"

fi

if [ "$FAIL_COUNT" -ne 0 ]; then

    echo "===== WO-07-B: PARTIAL ====="
    exit 1

fi

echo "===== WO-07-B: PASS ====="
