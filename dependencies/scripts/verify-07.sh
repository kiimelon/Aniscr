#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/output"

export PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

python3 - "$ROOT" <<'PY'
from pathlib import Path
import subprocess
import tempfile
import shlex
import sys

root = Path(sys.argv[1])
prefix = root / "output"
libdir = prefix / "lib"

def output(args):
    return subprocess.check_output(
        args, text=True
    ).strip()

cc = output(["xcrun", "--find", "clang"])
cxx = output(["xcrun", "--find", "clang++"])

sdk = output([
    "xcrun", "--sdk", "macosx", "--show-sdk-path"
])

expected = [
    "libbrotlicommon.a",
    "libbrotlidec.a",
    "libbrotlienc.a",
    "liblz4.a",
    "libzstd.a",
    "libz.a",
    "libbz2.a",
    "libsnappy.a",
    "libarchive.a",
    "libudfread.a",
    "libbluray.a",
]

for name in expected:

    p = libdir / name

    assert p.is_file(), f"Missing archive: {p}"

    arch = output([
        "xcrun", "lipo", "-archs", str(p)
    ])

    assert arch == "arm64", (name, arch)

print("Batch 07 archive inventory: PASS", flush=True)

projects = [
    ("brotli", ["libbrotlienc", "libbrotlidec"]),
    ("lz4", ["liblz4"]),
    ("zstd", ["libzstd"]),
    ("zlib", ["zlib"]),
    ("bzip2", ["bzip2"]),
    ("snappy", ["snappy"]),
    ("libarchive", ["libarchive"]),
    ("udfread", ["libudfread"]),
    ("bluray", ["libbluray"]),
]

with tempfile.TemporaryDirectory(
    prefix="aniscr-verify-07-"
) as directory:

    work = Path(directory)

    for name, packages in projects:

        print(
            f"\n===== VERIFY {name} =====",
            flush=True
        )

        flags = shlex.split(output([
            "pkg-config",
            "--static",
            "--cflags",
            "--libs",
            *packages
        ]))

        resolved = []

        for flag in flags:

            assert "/opt/homebrew/" not in flag, flag
            assert "/usr/local/" not in flag, flag
            assert flag != "-lstdc++", flag

            if flag.startswith("-l") and len(flag) > 2:

                candidate = libdir / (
                    "lib" + flag[2:] + ".a"
                )

                if candidate.is_file():

                    if name == "libarchive" and flag == "-larchive":

                        resolved.append(
                            "-Wl,-force_load," + str(candidate)
                        )

                    else:
                        resolved.append(str(candidate))

                    continue

                system_stub = (
                    Path(sdk) / "usr/lib"
                    / ("lib" + flag[2:] + ".tbd")
                )

                if not system_stub.exists():
                    raise RuntimeError(
                        f"Unresolved library: {flag}"
                    )

            resolved.append(flag)

        src = root / "tests" / f"test-{name}.c"

        compiler = cc
        standard = "-std=c11"

        if not src.is_file():

            src = src.with_suffix(".cpp")
            compiler = cxx
            standard = "-std=c++17"

            resolved = [
                f for f in resolved if f != "-lc++"
            ]

        assert src.is_file(), src

        exe = work / f"test-{name}"

        command = [
            compiler,
            standard,
            "-arch", "arm64",
            "-isysroot", sdk,
            "-mmacosx-version-min=27.2",
            "-I" + str(prefix / "include"),
            str(src),
            *resolved,
            "-o", str(exe),
        ]

        print(shlex.join(command), flush=True)

        subprocess.run(command, check=True)

        arch = output([
            "xcrun", "lipo", "-archs", str(exe)
        ])

        assert arch == "arm64", arch

        dependencies = output([
            "xcrun", "otool", "-L", str(exe)
        ])

        print(dependencies, flush=True)

        for line in dependencies.splitlines()[1:]:

            path = line.strip().split(
                " (compatibility version"
            )[0]

            assert path.startswith((
                "/usr/lib/",
                "/System/Library/"
            )), f"Unexpected dylib: {path}"

            if name in ("zlib", "bzip2", "libarchive"):

                assert not path.startswith((
                    "/usr/lib/libz.",
                    "/usr/lib/libbz2."
                )), f"Unexpected system compression library: {path}"

        subprocess.run(
            [str(exe)],
            check=True,
            timeout=120
        )

        print(
            f"===== {name}: PASS =====",
            flush=True
        )

print("\nFunctional tests: 9")
print("===== BATCH 07 REGRESSION: PASS =====")
PY
