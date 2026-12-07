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
import os
import sys

root = Path(sys.argv[1])
prefix = root / "output"

def output(args):
    return subprocess.check_output(
        args, text=True
    ).strip()

sdk = output([
    "xcrun", "--sdk", "macosx", "--show-sdk-path"
])

cc = output(["xcrun", "--find", "clang"])
cxx = output(["xcrun", "--find", "clang++"])

projects = [
    ("fontconfig", "fontconfig"),
    ("aribcaption", "libaribcaption"),
    ("uchardet", "uchardet"),
    ("openssl", "openssl"),
    ("libssh", "libssh"),
    ("xml2", "libxml-2.0"),
    ("zmq", "libzmq"),
    ("luajit", "luajit"),
    ("mujs", "mujs"),
    ("sdl2", "sdl2"),
]

expected = [
    "libfontconfig.a",
    "libaribcaption.a",
    "libuchardet.a",
    "libcrypto.a",
    "libssl.a",
    "libssh.a",
    "libxml2.a",
    "libzmq.a",
    "libluajit-5.1.a",
    "libmujs.a",
    "libSDL2.a",
    "libSDL2main.a",
]

for name in expected:
    p = prefix / "lib" / name
    assert p.is_file(), f"Missing archive: {p}"

    arch = output(["xcrun", "lipo", "-archs", str(p)])

    assert arch == "arm64", (name, arch)

print("Batch 06 archive inventory: PASS", flush=True)

font_root = prefix / "etc/fonts"

assert (font_root / "fonts.conf").is_file()
assert (font_root / "conf.d").is_dir()

broken = [
    p for p in font_root.rglob("*")
    if p.is_symlink() and not p.exists()
]

assert not broken, broken

print("Fontconfig runtime resources: PASS", flush=True)

with tempfile.TemporaryDirectory(
    prefix="aniscr-verify-06-"
) as directory:

    work = Path(directory)

    for name, package in projects:

        print(
            f"\n===== VERIFY {name} =====",
            flush=True
        )

        flags = shlex.split(output([
            "pkg-config",
            "--static",
            "--cflags",
            "--libs",
            package,
        ]))

        print(shlex.join(flags), flush=True)

        assert "-lstdc++" not in flags

        for flag in flags:

            assert "/opt/homebrew/" not in flag, flag
            assert "/usr/local/" not in flag, flag

        src = root / "tests" / f"test-{name}.c"
        compiler = cc
        standard = "-std=c11"

        if not src.is_file():
            src = src.with_suffix(".cpp")
            compiler = cxx
            standard = "-std=c++17"
            flags = [f for f in flags if f != "-lc++"]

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
            *flags,
            "-o", str(exe),
        ]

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

        subprocess.run(
            [str(exe)],
            check=True,
            timeout=120
        )

        print(
            f"===== {name}: PASS =====",
            flush=True
        )

print("\nFunctional tests: 10")
print("===== BATCH 06 REGRESSION: PASS =====")
PY
