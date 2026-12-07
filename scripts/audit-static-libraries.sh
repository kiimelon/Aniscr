#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

python3 - "$ROOT" "$@" <<'PY'
from pathlib import Path
import subprocess
import hashlib
import sys

root = Path(sys.argv[1])
expected = int(sys.argv[2]) if len(sys.argv) > 2 else 41

components = [
    ("Batch 01", "ffmpeg-arm-silicon-9.1"),
    ("Batch 02", "dependencies"),
    ("Batch 02", "libmpv-arm-silicon-0.42"),
]

stubs = {
    "libSPIRV.a",
    "libMachineIndependent.a",
    "libOSDependent.a",
    "libGenericCodeGen.a",
}

records = []
errors = []
aliases = []

print("===== STATIC LIBRARY INVENTORY =====")

for batch, component in components:
    directory = root / component / "output/lib"

    if not directory.is_dir():
        errors.append(f"Missing directory: {directory}")
        continue

    for p in sorted(directory.glob("*.a")):
        if p.is_symlink():
            aliases.append(
                (p.relative_to(root), p.readlink())
            )

            if not p.exists():
                errors.append(f"Broken symlink: {p}")

            continue

        if not p.is_file():
            continue

        result = subprocess.run(
            ["xcrun", "lipo", "-archs", str(p)],
            capture_output=True,
            text=True
        )

        arch = result.stdout.strip()
        size = p.stat().st_size

        kind = (
            "compatibility-stub"
            if p.name in stubs
            else "library"
        )

        valid = (
            result.returncode == 0
            and arch == "arm64"
            and size > 0
        )

        status = "PASS" if valid else "FAIL"

        if not valid:
            errors.append(
                f"{p.name}: {arch} {result.stderr}"
            )

        sha256 = hashlib.sha256(
            p.read_bytes()
        ).hexdigest()

        records.append([
            batch,
            component,
            p.name,
            str(p.relative_to(root)),
            str(size),
            arch,
            kind,
            sha256,
        ])

        print(
            f"{len(records):02d} "
            f"{batch:<9} "
            f"{p.name:<42} "
            f"{size / 1024:>10.1f} KiB "
            f"{arch:<8} {status}"
        )

print("\n===== SYMBOLIC LINKS (NOT COUNTED) =====")

for path, target in aliases:
    print(f"{path} -> {target}")

print("\n===== DYNAMIC LIBRARY CHECK =====")

for _, component in components:
    directory = root / component / "output"

    for p in directory.rglob("*.dylib"):
        errors.append(
            f"Unexpected dynamic library: {p}"
        )

print("\n===== BATCH SUMMARY =====")

for batch in ("Batch 01", "Batch 02"):
    count = sum(r[0] == batch for r in records)
    print(f"{batch}: {count}")

stub_count = sum(
    r[6] == "compatibility-stub" for r in records
)

total = len(records)
size = sum(int(r[4]) for r in records)

print(f"Total archives: {total}")
print(f"Compatibility stubs: {stub_count}")
print(f"Substantive archives: {total - stub_count}")
print(f"Total size: {size / 1024**2:.2f} MiB")
print(f"Progress: {total}/88 ({total/88*100:.2f}%)")

if total != expected:
    errors.append(
        f"Expected {expected} archives, found {total}"
    )

if errors:
    print("\n===== ERRORS =====")
    for error in errors:
        print(error)
    print("===== RESULT: FAIL =====")
    sys.exit(1)

manifest = root / "manifests/static-libraries.tsv"

manifest.write_text(
    "batch\tcomponent\tlibrary\tpath\t"
    "bytes\tarchitecture\ttype\tsha256\n"
    + "\n".join(
        "\t".join(r) for r in records
    )
    + "\n"
)

print(f"\nManifest: {manifest}")
print("===== RESULT: PASS =====")
PY
