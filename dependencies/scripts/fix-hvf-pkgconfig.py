#!/usr/bin/env python3

from pathlib import Path
import re

root = Path(__file__).resolve().parents[1] / "output"

count = 0

for p in sorted((root / "lib/pkgconfig").glob("*.pc")):

    s = p.read_text()

    updated = re.sub(
        r'(?<![\w,-])-lhvf\b',
        "-Wl,-weak-lhvf",
        s
    )

    if updated != s:

        p.write_text(updated)

        count += 1

        print("Weak HVF metadata:", p.name)

print("Metadata files updated:", count)
