#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/output"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
CC="$(xcrun --find clang)"

python3 - "$PREFIX" "$SDK" "$CC" "${1:-all}" <<'PY'
from pathlib import Path
import subprocess
import sys
import re

prefix = Path(sys.argv[1])
sdk = Path(sys.argv[2])
cc = sys.argv[3]
mode = sys.argv[4]

pc = prefix / "lib/pkgconfig"

def selected(name):
    return mode in ("all", name)

def add_field(s, key, value):
    pattern = rf"^{re.escape(key)}:[ \t]*(.*)$"
    m = re.search(pattern, s, re.M)

    if m:
        existing = m.group(1).strip()

        if value in existing:
            return s

        return (
            s[:m.start()]
            + f"{key}: {existing} {value}".rstrip()
            + s[m.end():]
        )

    return s.rstrip() + f"\n{key}: {value}\n"

if selected("fontconfig"):

    assert (sdk / "usr/lib/libexpat.tbd").is_file()

    macros = subprocess.check_output(
        [
            cc, "-isysroot", str(sdk),
            "-dM", "-E", "-x", "c",
            "-include", "expat.h", "-"
        ],
        input="",
        text=True
    )

    parts = []

    for name in ("MAJOR", "MINOR", "MICRO"):
        m = re.search(
            rf"^#define XML_{name}_VERSION\s+(\d+)$",
            macros,
            re.M
        )
        assert m, f"Missing Expat version: {name}"
        parts.append(m.group(1))

    version = ".".join(parts)

    (pc / "expat.pc").write_text(
        "Name: expat\n"
        "Description: Apple macOS SDK Expat\n"
        f"Version: {version}\n"
        "Libs: -lexpat\n"
        "Cflags:\n"
    )

    p = pc / "fontconfig.pc"

    s = p.read_text()

    for flag in ("-Wl,-weak-lhvf", "-lz", "-lbz2", "-liconv"):
        s = add_field(s, "Libs.private", flag)

    p.write_text(s)

    print(f"Fontconfig SDK Expat metadata: {version}")

for project, name in (
    ("uchardet", "uchardet"),
    ("zmq", "libzmq"),
):
    if selected(project):

        p = pc / f"{name}.pc"

        s = p.read_text()

        s = s.replace("-lstdc++", "-lc++")

        p.write_text(s)

        print(f"{name}: Apple libc++ metadata PASS")

if selected("libssh"):

    p = pc / "libssh.pc"

    s = p.read_text()

    s = add_field(
        s, "Requires.private", "openssl"
    )

    s = add_field(
        s, "Libs.private", "-lz"
    )

    p.write_text(s)

    print("libssh transitive dependencies: PASS")

print("Metadata correction: PASS")
PY
