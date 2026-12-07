#!/usr/bin/env python3

from pathlib import Path
import subprocess
import shlex
import os
import sys

ROOT = Path(__file__).resolve().parents[2]
PREFIX = ROOT / "dependencies" / "output"
LIB = PREFIX / "lib"

is_cxx = "clangxx" in Path(sys.argv[0]).name

compiler = os.environ.get(
    "ANISCR_REAL_CLANGXX" if is_cxx
    else "ANISCR_REAL_CLANG"
)

if not compiler:
    compiler = subprocess.check_output(
        ["xcrun", "--find", "clang++" if is_cxx else "clang"],
        text=True
    ).strip()

args = []

for arg in sys.argv[1:]:

    if arg == "-lstdc++":
        arg = "-lc++"

    if arg == "-lhvf":
        arg = "-Wl,-weak-lhvf"

    if arg == "-lvulkan":

        flags = subprocess.check_output(
            ["pkg-config", "--static", "--libs", "vulkan"],
            text=True
        )

        args.extend(shlex.split(flags))
        continue

    if arg.startswith("-l") and len(arg) > 2:

        archive = LIB / ("lib" + arg[2:] + ".a")

        if archive.is_file():
            arg = str(archive)

    args.append(arg)

os.execv(compiler, [compiler, *args])
