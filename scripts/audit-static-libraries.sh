#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

python3 - "$ROOT" "${1:-}" <<'PY'
from pathlib import Path
import hashlib
import re
import subprocess
import sys

root = Path(sys.argv[1])
requested = sys.argv[2]

env = (root / "dep-versions.env").read_text()

def number(key):
    match = re.search(
        rf"^{key}=(\d+)$", env, re.M
    )
    if not match:
        raise RuntimeError(f"Missing variable: {key}")
    return int(match.group(1))

registry = {}

for batch, body in re.findall(
    r'^BATCH_(\d+)_ARCHIVES="([^"]*)"',
    env, re.M
):
    names = body.split()

    assert len(names) == number(
        f"BATCH_{batch}_ARCHIVE_COUNT"
    )

    for name in names:
        assert name not in registry, name
        registry[name] = batch

match = re.search(
    r'^COMPATIBILITY_STUB_ARCHIVES="([^"]*)"',
    env, re.M
)

assert match

stubs = set(match.group(1).split())

assert stubs <= set(registry)
assert len(stubs) == number(
    "COMPATIBILITY_STUB_COUNT"
)

expected = number("VERIFIED_ARCHIVE_COUNT")

assert len(registry) == expected

assert expected - len(stubs) == number(
    "SUBSTANTIVE_ARCHIVE_COUNT"
)

if requested:
    assert int(requested) == expected, (
        f"Requested {requested}, registry contains {expected}"
    )

directories = [
    root / "ffmpeg-arm-silicon-9.1/output/lib",
    root / "libmpv-arm-silicon-0.42/output/lib",
    root / "dependencies/output/lib",
]

actual = {}

print("===== DISCOVERING STATIC ARCHIVES =====")

for directory in directories:
    assert directory.is_dir(), directory

    dynamic = list(directory.rglob("*.dylib"))

    assert not dynamic, (
        f"Unexpected dynamic libraries: {dynamic}"
    )

    for archive in sorted(directory.glob("*.a")):

        if archive.is_symlink():
            print(f"Skipping symlink: {archive.name}")
            continue

        assert archive.is_file(), archive

        assert archive.name not in actual, (
            f"Duplicate archive: {archive.name}"
        )

        actual[archive.name] = archive

missing = set(registry) - set(actual)
unexpected = set(actual) - set(registry)

assert not missing, f"Missing archives: {missing}"
assert not unexpected, f"Unexpected archives: {unexpected}"

print("Registry consistency: PASS")

rows = []
totals = {}
total_bytes = 0

print("\n===== ARCHITECTURE AND PLATFORM =====")

for index, (name, batch) in enumerate(
    registry.items(), 1
):
    archive = actual[name]

    arch = subprocess.check_output(
        ["xcrun", "lipo", "-archs", str(archive)],
        text=True
    ).strip()

    assert arch == "arm64", f"{name}: {arch}"

    members = subprocess.check_output(
        ["xcrun", "ar", "-t", str(archive)],
        text=True
    ).splitlines()

    assert members, f"Empty archive: {name}"

    macho = subprocess.check_output(
        ["xcrun", "otool", "-l", str(archive)],
        text=True,
        stderr=subprocess.STDOUT
    )

    platforms = re.findall(
        r"^\s*platform\s+(\S+)",
        macho, re.M
    )

    legacy = re.findall(
        r"^\s*cmd\s+(LC_VERSION_MIN_\S+)",
        macho, re.M
    )

    for platform in platforms:
        assert platform.lower() in {
            "1", "macos"
        }, f"{name}: {platform}"

    for command in legacy:
        assert command == "LC_VERSION_MIN_MACOSX", (
            f"{name}: {command}"
        )

    records = len(platforms) + len(legacy)

    if records == 0:
        assert name in stubs, (
            f"No macOS platform records: {name}"
        )

    size = archive.stat().st_size
    total_bytes += size

    digest = hashlib.sha256()

    with archive.open("rb") as stream:
        for chunk in iter(
            lambda: stream.read(1024 * 1024), b""
        ):
            digest.update(chunk)

    kind = "STUB" if name in stubs else "LIB"

    component = archive.relative_to(root).parts[0]

    rows.append([
        batch,
        component,
        name,
        str(archive.relative_to(root)),
        str(size),
        arch,
        kind,
        digest.hexdigest()
    ])

    totals[batch] = totals.get(batch, 0) + 1

    print(
        f"{index:02d} Batch {batch} "
        f"{name:<40} "
        f"{size / 1048576:7.2f} MiB "
        f"{arch} {kind} PASS"
    )

print("\n===== WRITING MANIFEST =====")

manifest = root / "manifests/static-libraries.tsv"
manifest.parent.mkdir(parents=True, exist_ok=True)

header = [
    "batch", "component", "library",
    "path", "bytes", "architecture",
    "type", "sha256"
]

content = "\n".join(
    "\t".join(row)
    for row in [header] + rows
) + "\n"

manifest.write_text(content)

print(manifest.relative_to(root))

print("\n===== AUDIT SUMMARY =====")

for batch, count in sorted(totals.items()):
    print(f"Batch {batch}: {count}")

print(f"Total archives: {expected}")
print(f"Substantive archives: {expected-len(stubs)}")
print(f"Compatibility stubs: {len(stubs)}")
print(f"Total size: {total_bytes/1048576:.2f} MiB")
print("Architecture: ARM64")
print("Dynamic library artifacts: none")
print("Registry consistency: PASS")
print("===== RESULT: PASS =====")
PY
