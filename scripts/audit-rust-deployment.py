#!/usr/bin/env python3

from pathlib import Path
from collections import Counter
import importlib
import hashlib
import subprocess
import tempfile
import json
import struct
import sys

ROOT = Path(__file__).resolve().parents[1]

sys.path.insert(0, str(ROOT / "scripts"))

auditor = importlib.import_module("audit-deployment")

TARGET = (12, 0, 0)
RUST_BASE = (11, 0, 0)

def digest(data):
    return hashlib.sha256(data).hexdigest()

def runtime_index():

    directory = Path(subprocess.check_output(
        [
            "rustc",
            "--print", "target-libdir",
            "--target", "aarch64-apple-darwin"
        ],
        text=True
    ).strip())

    assert directory.is_dir(), directory

    print("Rust runtime directory:", directory)

    index = {}

    archives = sorted(directory.glob("*.rlib"))

    assert archives, "Rust runtime archives not found"

    for path in archives:

        for name, data in auditor.members(path):

            if data[:4] != b"\xcf\xfa\xed\xfe":
                continue

            index[digest(data)] = {
                "archive": path.name,
                "member": str(name)
            }

    print("Indexed Rust runtime objects:", len(index))

    return index

def object_archive(path, data):

    # Temporary archive for validation only.
    # Original Mach-O object bytes remain unchanged.

    fields = [
        "member.o/".ljust(16),
        "0".ljust(12),
        "0".ljust(6),
        "0".ljust(6),
        "100644".ljust(8),
        str(len(data)).ljust(10),
        "`\n"
    ]

    header = "".join(fields).encode("ascii")

    assert len(header) == 60

    path.write_bytes(
        b"!<arch>\n"
        + header
        + data
        + (b"\n" if len(data) % 2 else b"")
    )

def audit_rust(path):

    index = runtime_index()

    counts = Counter()
    exceptions = []
    rejected = []

    with tempfile.TemporaryDirectory(
        prefix="aniscr-rust-audit-"
    ) as work:

        temporary = Path(work) / "member.a"

        for name, data in auditor.members(path):

            object_archive(temporary, data)

            try:

                auditor.audit(temporary, TARGET)

                counts["macOS 12.0"] += 1

                continue

            except RuntimeError as strict_error:

                fingerprint = digest(data)

                origin = index.get(fingerprint)

                if origin is None:

                    rejected.append({
                        "member": str(name),
                        "reason": str(strict_error),
                        "sha256": fingerprint
                    })

                    continue

                try:

                    auditor.audit(temporary, RUST_BASE)

                except RuntimeError as error:

                    rejected.append({
                        "member": str(name),
                        "reason": str(error),
                        "origin": origin
                    })

                    continue

                counts["Verified Rust macOS 11.0"] += 1

                exceptions.append({
                    "member": str(name),
                    "sha256": fingerprint,
                    "origin": origin,
                    "deployment": "11.0"
                })

    print("\n===== RUST DEPLOYMENT SUMMARY =====")

    for key, value in counts.items():
        print(f"{key}: {value}")

    print("Rejected objects:", len(rejected))

    for item in rejected:
        print(json.dumps(item, ensure_ascii=False))

    report = {
        "archive": path.name,
        "sha256": digest(path.read_bytes()),
        "rustc": subprocess.check_output(
            ["rustc", "-Vv"],
            text=True
        ).strip(),
        "required_deployment": "12.0",
        "counts": dict(counts),
        "verified_runtime_objects": exceptions,
        "rejected_objects": rejected,
        "status": "FAIL" if rejected else "PASS"
    }

    destination = (
        ROOT / "manifests" / "rust-deployment.json"
    )

    destination.write_text(
        json.dumps(report, indent=2) + "\n"
    )

    print("Report:", destination)

    assert not rejected, "Rust deployment audit failed"
    assert sum(counts.values()) > 0

    print("===== RUST DEPLOYMENT AUDIT: PASS =====")

    return sum(counts.values())

if __name__ == "__main__":

    audit_rust(Path(sys.argv[1]))
