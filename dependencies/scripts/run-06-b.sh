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
        f"\n# {key} (Batch 06)\n"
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

BATCH=06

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
        f"\n# {key} (Batch 06)\n"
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

build_xml2() {

    local base="https://download.gnome.org/sources/libxml2/2.15"
    local version="2.15.4"
    local digest

    digest="$(
        curl -fsSL --retry 3 \
            "$base/libxml2-$version.sha256sum" |
        awk -v name="libxml2-$version.tar.xz" \
            '$2==name {print $1}'
    )"

    [[ "$digest" =~ ^[0-9a-fA-F]{64}$ ]]

    prepare_archive \
        xml2 LIBXML2 "$version" \
        "$base/libxml2-$version.tar.xz" \
        "$digest"

    cmake_build \
        -DBUILD_SHARED_LIBS=OFF \
        -DLIBXML2_WITH_PROGRAMS=OFF \
        -DLIBXML2_WITH_TESTS=OFF \
        -DLIBXML2_WITH_PYTHON=OFF \
        -DLIBXML2_WITH_LZMA=OFF \
        -DLIBXML2_WITH_ZLIB=ON \
        -DLIBXML2_WITH_ICONV=ON \
        -DLIBXML2_WITH_ICU=OFF \
        -DZLIB_LIBRARY="$SDKROOT/usr/lib/libz.tbd" \
        -DZLIB_INCLUDE_DIR="$SDKROOT/usr/include"

    verify_release xml2 \
        "-I$STAGE$PREFIX/include/libxml2" \
        -lz -liconv -lm -pthread
}

build_zmq() {

    prepare \
        zmq \
        https://github.com/zeromq/libzmq.git \
        v4.3.5 \
        ZMQ

    cmake_build \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
        -DBUILD_SHARED=OFF \
        -DBUILD_STATIC=ON \
        -DBUILD_TESTS=OFF \
        -DZMQ_BUILD_TESTS=OFF \
        -DWITH_LIBSODIUM=OFF \
        -DWITH_LIBBSD=OFF \
        -DWITH_LIBUNWIND=OFF \
        -DWITH_DOCS=OFF \
        -DWITH_PERF_TOOL=OFF \
        -DENABLE_DRAFTS=OFF \
        -DENABLE_CURVE=ON

    verify_install zmq \
        -lc++ -lm -pthread

    bash "$ROOT/scripts/fix-06-pkgconfig.sh" zmq
}

build_luajit() {

    local repo="https://github.com/LuaJIT/LuaJIT.git"
    local branch="v2.1"
    local commit

    commit="$(
        sed -n 's/^LUAJIT_COMMIT="\([^"]*\)"$/\1/p' \
            "$REPO/dep-versions.env"
    )"

    if [ -z "$commit" ]; then
        commit="$(
            git ls-remote "$repo" "refs/heads/$branch" |
            awk 'NR==1 {print $1}'
        )"
    fi

    [[ "$commit" =~ ^[0-9a-f]{40}$ ]]

    VERSION="2.1-${commit:0:12}"
    SRC="$ROOT/source/luajit-$VERSION"
    BUILD="$ROOT/build/luajit-$VERSION"
    STAGE="$ROOT/build/luajit-install"

    mkdir -p "$BUILD" "$STAGE"

    if [ ! -d "$SRC/.git" ]; then
        git clone \
            --branch "$branch" \
            "$repo" "$SRC"
    fi

    if ! git -C "$SRC" cat-file -e "$commit^{commit}" 2>/dev/null
    then
        git -C "$SRC" fetch origin "$commit"
    fi

    git -C "$SRC" checkout --detach "$commit"

    test "$(git -C "$SRC" rev-parse HEAD)" = "$commit"
    test -z "$(git -C "$SRC" status --porcelain)"

    python3 - "$REPO/dep-versions.env" \
        "$VERSION" "$repo" "$branch" "$commit" <<'PY'
from pathlib import Path
import sys
import re

p = Path(sys.argv[1])
s = p.read_text()

keys = {
    "LUAJIT_VERSION": sys.argv[2],
    "LUAJIT_REPO": sys.argv[3],
    "LUAJIT_BRANCH": sys.argv[4],
    "LUAJIT_COMMIT": sys.argv[5],
}

for key, value in keys.items():
    m = re.search(
        rf'^{key}="([^"]*)"$',
        s, re.M
    )
    if m and m.group(1) != value:
        raise SystemExit(f"Source lock mismatch: {key}")

if not re.search(r'^LUAJIT_COMMIT=', s, re.M):
    marker = "# BEGIN STATIC ARCHIVE REGISTRY"
    block = "# LuaJIT (Batch 06)\n"
    block += "".join(
        f'{key}="{value}"\n'
        for key,value in keys.items()
    )
    assert marker in s
    s = s.replace(marker, block + "\n" + marker, 1)
    p.write_text(s)

print("LuaJIT source lock: PASS")
PY

    local work="$BUILD/work"

    mkdir -p "$work"

    rsync -a --delete "$SRC/" "$work/"

    (
        cd "$work"

        export MACOSX_DEPLOYMENT_TARGET="$ANISCR_DEPLOYMENT_TARGET"

        make clean

        make -j"$JOBS" \
            BUILDMODE=static \
            CC="$CC" \
            TARGET_CFLAGS="-arch arm64 -mcpu=$ANISCR_CPU_BASELINE -isysroot $SDKROOT" \
            TARGET_LDFLAGS="-arch arm64 -mcpu=$ANISCR_CPU_BASELINE -isysroot $SDKROOT"

        make \
            BUILDMODE=static \
            PREFIX="$PREFIX" \
            DESTDIR="$STAGE" \
            install
    )

    test -f "$STAGE$PREFIX/lib/libluajit-5.1.a"

    verify_install luajit \
        "-I$STAGE$PREFIX/include/luajit-2.1" \
        -lm -pthread

}

build_mujs() {

    local repo="https://codeberg.org/ccxvii/mujs.git"
    local tag="1.3.11"

    if ! git ls-remote --exit-code --tags \
        "$repo" "refs/tags/$tag" >/dev/null 2>&1
    then
        tag="v1.3.11"
    fi

    prepare mujs "$repo" "$tag" MUJS

    local work="$BUILD/work"

    mkdir -p "$work"

    rsync -a --delete "$SRC/" "$work/"

    (
        cd "$work"

        make -j"$JOBS" \
            CC="$CC" \
            CFLAGS="-O2 -fPIC -arch arm64 -mcpu=$ANISCR_CPU_BASELINE -isysroot $SDKROOT -mmacosx-version-min=$ANISCR_DEPLOYMENT_TARGET" \
            build/release/libmujs.a
    )

    test -f "$work/build/release/libmujs.a"

    local inst="$STAGE$PREFIX"

    mkdir -p \
        "$inst/lib/pkgconfig" \
        "$inst/include"

    cp "$work/build/release/libmujs.a" "$inst/lib/"
    cp "$work/mujs.h" "$inst/include/"

    cat > "$inst/lib/pkgconfig/mujs.pc" <<PC
prefix=$PREFIX
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: mujs
Description: MuJS JavaScript interpreter
Version: 1.3.11
Libs: -L\${libdir} -lmujs
Libs.private: -lm
Cflags: -I\${includedir}
PC

    verify_install mujs -lm
}

build_sdl2() {

    prepare \
        sdl2 \
        https://github.com/libsdl-org/SDL.git \
        release-2.32.10 \
        SDL2

    cmake_build \
        -DSDL_SHARED=OFF \
        -DSDL_STATIC=ON \
        -DSDL_TEST=OFF \
        -DSDL_TESTS=OFF \
        -DSDL_INSTALL_TESTS=OFF \
        -DSDL_FRAMEWORK=OFF \
        -DSDL_X11=OFF \
        -DSDL_WAYLAND=OFF \
        -DSDL_COCOA=ON \
        -DSDL_METAL=ON \
        -DSDL_COREAUDIO=ON \
        -DSDL_HIDAPI=ON

    local pcdir="$STAGE$PREFIX/lib/pkgconfig"

    test -f "$pcdir/sdl2.pc"

    local flags

    flags="$(
        PKG_CONFIG_PATH="" \
        PKG_CONFIG_LIBDIR="$pcdir" \
        pkg-config --static --libs sdl2
    )"

    echo "SDL2 static link flags: $flags"

    local extra=()
    local token
    local -a tokens

    read -r -a tokens <<< "$flags"

    for token in "${tokens[@]}"
    do
        case "$token" in
            -lSDL2|-lSDL2main|-L"$PREFIX/lib")
                ;;
            *)
                extra+=("$token")
                ;;
        esac
    done

    verify_install sdl2 \
        "-I$STAGE$PREFIX/include/SDL2" \
        "${extra[@]}"
}

case "$MODE" in
    all|xml2|zmq|luajit|mujs|sdl2)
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

for name in xml2 zmq luajit mujs sdl2
do
    if [ "$MODE" != all ] && [ "$MODE" != "$name" ]; then
        continue
    fi

    printf '\n===== WO-06-B: %s =====\n' "$name"

    set +e

    (
        set -euo pipefail
        "build_$name"
    ) 2>&1 | tee "$ROOT/logs/06-b-$name.log"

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

printf '\n===== WO-06-B SUMMARY =====\n'

echo "Passed ($PASS_COUNT):$PASSED"
echo "Failed ($FAIL_COUNT):$FAILED"

source "$REPO/dep-versions.env"

echo "Batch 06 archives: $BATCH_06_ARCHIVE_COUNT"
echo "Total archives: $VERIFIED_ARCHIVE_COUNT"
echo "Substantive archives: $SUBSTANTIVE_ARCHIVE_COUNT"

if [ "${ANISCR_DEFER_GLOBAL_AUDIT:-0}" != 1 ]; then
    bash "$REPO/scripts/audit-static-libraries.sh"
fi

if [ "$FAIL_COUNT" -ne 0 ]; then
    echo "===== WO-06-B: PARTIAL ====="
    exit 1
fi

echo "===== WO-06-B: PASS ====="
