#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/output"
SDK="$(xcrun --sdk macosx --show-sdk-path)"

python3 - "$PREFIX" "$SDK" <<'PY'
from pathlib import Path
import subprocess
import sys
import re

prefix = Path(sys.argv[1])
sdk = Path(sys.argv[2])

archive = prefix / "lib/libarchive.a"
p = prefix / "lib/pkgconfig/libarchive.pc"

assert archive.is_file()
assert p.is_file()

s = p.read_text()

symbols = subprocess.check_output(
    ["xcrun", "nm", "-u", str(archive)],
    text=True
)

print("Checking libarchive external symbols")

charset_available = any(
    p.exists()
    for p in (
        prefix / "lib/libcharset.a",
        sdk / "usr/lib/libcharset.tbd",
    )
)

if not charset_available:
    s = re.sub(
        r"(?<!\S)-lcharset(?!\S)",
        "",
        s
    )
    print("Unavailable libcharset flag removed; link test required")

def add_private(flag):

    global s

    if flag in s.split():
        return

    m = re.search(
        r"^Libs\.private:[^\n]*",
        s, re.M
    )

    if m:
        s = (
            s[:m.end()] + " " + flag
            + s[m.end():]
        )
    else:
        s = s.rstrip() + "\nLibs.private: " + flag + "\n"

if re.search(
    r"_(EVP_|OPENSSL_|HMAC_|RAND_|BIO_|PKCS5_)",
    symbols
):
    add_private("-lcrypto")

if re.search(
    r"_(xml[A-Z]|xmlTextReader)",
    symbols
):
    add_private("-lxml2")
    add_private("-lz")
    add_private("-liconv")

p.write_text(s)

print(p.read_text())
print("libarchive metadata correction: COMPLETE")
PY
